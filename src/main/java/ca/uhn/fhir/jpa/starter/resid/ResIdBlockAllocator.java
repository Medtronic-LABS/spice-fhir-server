package ca.uhn.fhir.jpa.starter.resid;

import ca.uhn.fhir.rest.server.exceptions.InternalErrorException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.jdbc.datasource.DataSourceUtils;

import javax.sql.DataSource;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.LongSupplier;

/**
 * Loads {@code uhis_res_id_block} rows and allocates IDs from the partition's sequence.
 *
 * <p>Mirrors HAPI's own pooled/hi-lo optimizer instead of bypassing it: each physical
 * {@code nextval()} call reserves a contiguous batch of
 * {@link ResIdBlockConstants#ALLOCATION_BATCH_SIZE} ids (the underlying sequence is created
 * with a matching {@code INCREMENT BY}), and ids in between are handed out from an in-memory
 * per-partition cursor rather than a DB round trip per resource. Connections are acquired via
 * {@link DataSourceUtils} so a lookup/refill that happens inside an active Spring transaction
 * reuses that transaction's connection instead of checking out a second one from the pool.
 *
 * <p>Failures are hard errors — never fall back to the global sequence.
 */
public final class ResIdBlockAllocator {

	private static final Logger ourLog = LoggerFactory.getLogger(ResIdBlockAllocator.class);

	private final Map<Integer, ResIdBlockAssignment> cacheByPartitionId = new ConcurrentHashMap<>();
	private final Map<Integer, PartitionIdRange> rangeByPartitionId = new ConcurrentHashMap<>();

	public long nextResId(int partitionId) {
		ResIdBlockAssignment assignment = resolve(partitionId);
		PartitionIdRange range = rangeByPartitionId.computeIfAbsent(partitionId, p -> new PartitionIdRange());
		long id = range.next(() -> nextVal(assignment.getSequenceName()), assignment.getBlockIndex());
		if (!ResIdBlockConstants.isInBlock(assignment.getBlockIndex(), id)) {
			throw new InternalErrorException("Sequence "
					+ assignment.getSequenceName()
					+ " produced res_id "
					+ id
					+ " outside block "
					+ assignment.getBlockIndex()
					+ " range ["
					+ ResIdBlockConstants.inclusiveMin(assignment.getBlockIndex())
					+ ", "
					+ ResIdBlockConstants.inclusiveMax(assignment.getBlockIndex())
					+ "]");
		}
		return id;
	}

	public ResIdBlockAssignment resolve(int partitionId) {
		ResIdBlockAssignment cached = cacheByPartitionId.get(partitionId);
		if (cached != null) {
			return cached;
		}
		ResIdBlockAssignment loaded = load(partitionId);
		cacheByPartitionId.put(partitionId, loaded);
		return loaded;
	}

	/** Test helper: seed the mapping cache without hitting the DB. */
	void putForTest(ResIdBlockAssignment assignment) {
		cacheByPartitionId.put(assignment.getPartitionId(), assignment);
	}

	/** Test helper: seed the in-memory allocation range without hitting the DB. */
	void putRangeForTest(int partitionId, PartitionIdRange range) {
		rangeByPartitionId.put(partitionId, range);
	}

	void clearCache() {
		cacheByPartitionId.clear();
		rangeByPartitionId.clear();
	}

	private ResIdBlockAssignment load(int partitionId) {
		DataSource dataSource = requireDataSource();
		String sql = "SELECT partition_id, block_index, sequence_name FROM uhis_res_id_block WHERE partition_id = ?";
		Connection connection = DataSourceUtils.getConnection(dataSource);
		try (PreparedStatement ps = connection.prepareStatement(sql)) {
			ps.setInt(1, partitionId);
			try (ResultSet rs = ps.executeQuery()) {
				if (!rs.next()) {
					throw new InternalErrorException(
							"No res_id block assignment for partition_id="
									+ partitionId
									+ ". Onboard the district (uhis_res_id_block + seq_resource_id_pN) before writing.");
				}
				int blockIndex = rs.getInt("block_index");
				String sequenceName = rs.getString("sequence_name");
				String expected = ResIdBlockConstants.sequenceNameForBlock(blockIndex);
				if (!expected.equals(sequenceName)) {
					ourLog.warn(
							"uhis_res_id_block sequence_name '{}' for partition {} differs from convention '{}'",
							sequenceName,
							partitionId,
							expected);
				}
				return new ResIdBlockAssignment(partitionId, blockIndex, sequenceName);
			}
		} catch (InternalErrorException e) {
			throw e;
		} catch (SQLException e) {
			throw new InternalErrorException(
					"Failed to load res_id block assignment for partition_id=" + partitionId + ": " + e.getMessage(),
					e);
		} finally {
			DataSourceUtils.releaseConnection(connection, dataSource);
		}
	}

	/**
	 * Reserves the next batch of {@link ResIdBlockConstants#ALLOCATION_BATCH_SIZE} ids by
	 * calling {@code nextval()} once. The underlying sequence's {@code INCREMENT BY} must equal
	 * that batch size, so the returned value is the low end of a contiguous, exclusively-ours
	 * range of that many ids.
	 */
	private long nextVal(String sequenceName) {
		if (!sequenceName.matches("^seq_resource_id_p[1-9][0-9]*$")) {
			throw new InternalErrorException("Refusing nextval on unexpected sequence name: " + sequenceName);
		}
		DataSource dataSource = requireDataSource();
		Connection connection = DataSourceUtils.getConnection(dataSource);
		try (Statement statement = connection.createStatement();
				ResultSet rs = statement.executeQuery("SELECT nextval('" + sequenceName + "')")) {
			if (!rs.next()) {
				throw new InternalErrorException("nextval(" + sequenceName + ") returned no row");
			}
			long id = rs.getLong(1);
			// Postgres raises when MAXVALUE is exceeded; treat null/zero as defensive guard.
			if (rs.wasNull()) {
				throw new InternalErrorException("nextval(" + sequenceName + ") returned NULL");
			}
			return id;
		} catch (SQLException e) {
			String message = e.getMessage() != null ? e.getMessage() : e.getClass().getSimpleName();
			if (message.toLowerCase().contains("reached maximum value")) {
				throw new InternalErrorException(
						"res_id block exhausted for sequence " + sequenceName + ": " + message, e);
			}
			throw new InternalErrorException("Failed nextval(" + sequenceName + "): " + message, e);
		} finally {
			DataSourceUtils.releaseConnection(connection, dataSource);
		}
	}

	private static DataSource requireDataSource() {
		DataSource dataSource = ResIdBlockDataSourceHolder.getDataSource();
		if (dataSource == null) {
			throw new InternalErrorException(
					"ResIdBlockDataSourceHolder has no DataSource; cannot allocate per-district res_id");
		}
		return dataSource;
	}

	/**
	 * Per-partition in-memory cursor over the current allocation batch. {@code synchronized}
	 * so concurrent resource creates on the same partition never receive the same id, and the
	 * ceiling is clamped to the block's inclusive max so a batch straddling a block boundary
	 * can never hand out an id belonging to the next block.
	 */
	static final class PartitionIdRange {
		private long cursor = 0;
		private long ceiling = -1;

		synchronized long next(LongSupplier refill, int blockIndex) {
			if (cursor > ceiling) {
				long lo = refill.getAsLong();
				cursor = lo;
				ceiling = Math.min(
						lo + ResIdBlockConstants.ALLOCATION_BATCH_SIZE - 1, ResIdBlockConstants.inclusiveMax(blockIndex));
			}
			return cursor++;
		}
	}
}
