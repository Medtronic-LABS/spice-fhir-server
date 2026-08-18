package ca.uhn.fhir.jpa.starter.resid;

import ca.uhn.fhir.interceptor.model.RequestPartitionId;
import ca.uhn.fhir.jpa.dao.tx.HapiTransactionService;
import ca.uhn.fhir.rest.server.exceptions.InternalErrorException;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import javax.sql.DataSource;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.atomic.AtomicLong;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class DistrictResIdSequenceMassagerTest {

	private DistrictResIdSequenceMassager massager;

	@BeforeEach
	void setUp() {
		massager = new DistrictResIdSequenceMassager(new ResIdBlockAllocator());
		ResIdBlockDataSourceHolder.clear();
		clearPartitionThreadLocal();
	}

	@AfterEach
	void tearDown() {
		ResIdBlockDataSourceHolder.clear();
		clearPartitionThreadLocal();
	}

	@Test
	void generate_ignoresNonResourceIdGenerators() {
		assertThat(massager.generate("SEQ_RESTAG_ID")).isNull();
	}

	@Test
	void massage_refusesResourceIdFallback() {
		assertThatThrownBy(() -> massager.massage(ResIdBlockConstants.RESOURCE_ID_GENERATOR, 42L))
				.isInstanceOf(InternalErrorException.class)
				.hasMessageContaining("refusing to massage");
	}

	@Test
	void generate_withoutPartitionContext_fails() {
		assertThatThrownBy(() -> massager.generate(ResIdBlockConstants.RESOURCE_ID_GENERATOR))
				.isInstanceOf(InternalErrorException.class)
				.hasMessageContaining("No request partition");
	}

	@Test
	void generate_forDistrict1_continuesInsideBlock1() throws Exception {
		stubLookupAndNextval(1, "seq_resource_id_p1", 1_000_001L);

		Long id = runWithPartition(52, () -> massager.generate(ResIdBlockConstants.RESOURCE_ID_GENERATOR));
		assertThat(id).isEqualTo(1_000_001L);
		assertThat(ResIdBlockConstants.isInBlock(1, id)).isTrue();
	}

	@Test
	void generate_forDistrict2_usesBlock2Range() throws Exception {
		stubLookupAndNextval(2, "seq_resource_id_p2", 100_000_000_000L);

		Long id = runWithPartition(33, () -> massager.generate(ResIdBlockConstants.RESOURCE_ID_GENERATOR));
		assertThat(id).isEqualTo(100_000_000_000L);
		assertThat(ResIdBlockConstants.isInBlock(2, id)).isTrue();
		assertThat(ResIdBlockConstants.isInBlock(1, id)).isFalse();
	}

	@Test
	void generate_sharedPartition0_usesBlock1() throws Exception {
		stubLookupAndNextval(1, "seq_resource_id_p1", 42L);

		Long id = runWithPartition(0, () -> massager.generate(ResIdBlockConstants.RESOURCE_ID_GENERATOR));
		assertThat(id).isEqualTo(42L);
		assertThat(ResIdBlockConstants.isInBlock(1, id)).isTrue();
	}

	@Test
	void generate_missingMapping_fails() throws Exception {
		DataSource ds = mock(DataSource.class);
		Connection conn = mock(Connection.class);
		PreparedStatement ps = mock(PreparedStatement.class);
		ResultSet rs = mock(ResultSet.class);
		when(ds.getConnection()).thenReturn(conn);
		when(conn.prepareStatement(anyString())).thenReturn(ps);
		when(ps.executeQuery()).thenReturn(rs);
		when(rs.next()).thenReturn(false);
		ResIdBlockDataSourceHolder.setDataSource(ds);

		assertThatThrownBy(() -> runWithPartition(99, () -> massager.generate(ResIdBlockConstants.RESOURCE_ID_GENERATOR)))
				.isInstanceOf(InternalErrorException.class)
				.hasMessageContaining("No res_id block assignment");
	}

	@Test
	void generate_outOfBlockValue_fails() throws Exception {
		stubLookupAndNextval(1, "seq_resource_id_p1", 100_000_000_000L);

		assertThatThrownBy(() -> runWithPartition(52, () -> massager.generate(ResIdBlockConstants.RESOURCE_ID_GENERATOR)))
				.isInstanceOf(InternalErrorException.class)
				.hasMessageContaining("outside block");
	}

	@Test
	void concurrentAllocation_sameDistrict_noDuplicates() throws Exception {
		AtomicLong counter = new AtomicLong(500);
		stubDynamicNextval(partitionId -> 1, partitionId -> "seq_resource_id_p1", counter);

		int threads = 8;
		int perThread = 25;
		ExecutorService pool = Executors.newFixedThreadPool(threads);
		List<Callable<Long>> tasks = new ArrayList<>();
		for (int i = 0; i < threads * perThread; i++) {
			tasks.add(() -> runWithPartition(52, () -> massager.generate(ResIdBlockConstants.RESOURCE_ID_GENERATOR)));
		}
		List<Future<Long>> futures = pool.invokeAll(tasks);
		pool.shutdown();

		Set<Long> ids = new HashSet<>();
		for (Future<Long> f : futures) {
			Long id = f.get();
			assertThat(ResIdBlockConstants.isInBlock(1, id)).isTrue();
			assertThat(ids.add(id)).as("duplicate id %s", id).isTrue();
		}
		assertThat(ids).hasSize(threads * perThread);
	}

	@Test
	void concurrentAllocation_acrossDistricts_noOverlap() throws Exception {
		AtomicLong p1 = new AtomicLong(0);
		AtomicLong p2 = new AtomicLong(100_000_000_000L - ResIdBlockConstants.ALLOCATION_BATCH_SIZE);
		DataSource ds = mock(DataSource.class);
		when(ds.getConnection()).thenAnswer(inv -> partitionAwareConnection(p1, p2));
		ResIdBlockDataSourceHolder.setDataSource(ds);

		ExecutorService pool = Executors.newFixedThreadPool(4);
		List<Callable<Long>> tasks = new ArrayList<>();
		for (int i = 0; i < 20; i++) {
			tasks.add(() -> runWithPartition(52, () -> massager.generate(ResIdBlockConstants.RESOURCE_ID_GENERATOR)));
			tasks.add(() -> runWithPartition(33, () -> massager.generate(ResIdBlockConstants.RESOURCE_ID_GENERATOR)));
		}
		List<Future<Long>> futures = pool.invokeAll(tasks);
		pool.shutdown();

		Set<Long> d1 = new HashSet<>();
		Set<Long> d2 = new HashSet<>();
		for (Future<Long> f : futures) {
			Long id = f.get();
			if (ResIdBlockConstants.isInBlock(1, id)) {
				assertThat(d1.add(id)).isTrue();
			} else if (ResIdBlockConstants.isInBlock(2, id)) {
				assertThat(d2.add(id)).isTrue();
			} else {
				throw new AssertionError("id outside both blocks: " + id);
			}
		}
		assertThat(d1).hasSize(20);
		assertThat(d2).hasSize(20);
		assertThat(Collections.disjoint(d1, d2)).isTrue();
	}

	@Test
	void generate_manyCallsSamePartition_batchesIntoFewDbCalls() throws Exception {
		int batch = (int) ResIdBlockConstants.ALLOCATION_BATCH_SIZE;
		java.util.concurrent.atomic.AtomicInteger nextvalCalls = new java.util.concurrent.atomic.AtomicInteger();
		AtomicLong counter = new AtomicLong(1000L - ResIdBlockConstants.ALLOCATION_BATCH_SIZE);
		stubDynamicNextval(p -> 1, p -> "seq_resource_id_p1", counter, nextvalCalls);

		Set<Long> ids = new HashSet<>();
		int totalCalls = batch + 1; // one full batch, plus one that forces a refill
		for (int i = 0; i < totalCalls; i++) {
			Long id = runWithPartition(52, () -> massager.generate(ResIdBlockConstants.RESOURCE_ID_GENERATOR));
			assertThat(ids.add(id)).as("duplicate id %s", id).isTrue();
		}

		assertThat(nextvalCalls.get())
				.as("nextval() should be called once per %s ids, not once per resource", batch)
				.isEqualTo(2);
		assertThat(ids).hasSize(totalCalls);
	}

	@FunctionalInterface
	private interface IntFunction<R> {
		R apply(int value);
	}

	/**
	 * Seeds a mock DataSource so the FIRST underlying {@code nextval()} call returns
	 * {@code nextVal}, matching a real {@code INCREMENT BY} {@link ResIdBlockConstants#ALLOCATION_BATCH_SIZE}
	 * Postgres sequence (each physical call jumps by the batch size, not by 1).
	 */
	private void stubLookupAndNextval(int blockIndex, String sequenceName, long nextVal) throws SQLException {
		AtomicLong counter = new AtomicLong(nextVal - ResIdBlockConstants.ALLOCATION_BATCH_SIZE);
		stubDynamicNextval(p -> blockIndex, p -> sequenceName, counter, null);
	}

	private void stubDynamicNextval(
			IntFunction<Integer> blockForPartition, IntFunction<String> seqForPartition, AtomicLong counter)
			throws SQLException {
		stubDynamicNextval(blockForPartition, seqForPartition, counter, null);
	}

	/** @param nextvalCallCount optional counter incremented once per underlying nextval() call. */
	private void stubDynamicNextval(
			IntFunction<Integer> blockForPartition,
			IntFunction<String> seqForPartition,
			AtomicLong counter,
			java.util.concurrent.atomic.AtomicInteger nextvalCallCount)
			throws SQLException {
		DataSource ds = mock(DataSource.class);
		when(ds.getConnection()).thenAnswer(inv -> {
			Connection conn = mock(Connection.class);
			PreparedStatement ps = mock(PreparedStatement.class);
			ResultSet lookupRs = mock(ResultSet.class);
			final int[] partitionHolder = new int[] {-1};
			when(conn.prepareStatement(anyString())).thenReturn(ps);
			doAnswer(a -> {
						partitionHolder[0] = a.getArgument(1);
						return null;
					})
					.when(ps)
					.setInt(eq(1), org.mockito.ArgumentMatchers.anyInt());
			when(ps.executeQuery()).thenReturn(lookupRs);
			when(lookupRs.next()).thenReturn(true);
			when(lookupRs.getInt("block_index")).thenAnswer(a -> blockForPartition.apply(partitionHolder[0]));
			when(lookupRs.getString("sequence_name")).thenAnswer(a -> seqForPartition.apply(partitionHolder[0]));

			Statement st = mock(Statement.class);
			ResultSet nextRs = mock(ResultSet.class);
			when(conn.createStatement()).thenReturn(st);
			when(st.executeQuery(anyString())).thenReturn(nextRs);
			when(nextRs.next()).thenReturn(true);
			when(nextRs.getLong(1)).thenAnswer(a -> {
				if (nextvalCallCount != null) {
					nextvalCallCount.incrementAndGet();
				}
				// A real sequence's nextval() jumps by the full INCREMENT BY on every physical
				// call, regardless of how many logical ids the caller consumes in between.
				return counter.addAndGet(ResIdBlockConstants.ALLOCATION_BATCH_SIZE);
			});
			return conn;
		});
		ResIdBlockDataSourceHolder.setDataSource(ds);
	}

	private Connection partitionAwareConnection(AtomicLong p1, AtomicLong p2) throws SQLException {
		Connection conn = mock(Connection.class);
		PreparedStatement ps = mock(PreparedStatement.class);
		ResultSet lookupRs = mock(ResultSet.class);
		when(conn.prepareStatement(anyString())).thenReturn(ps);
		when(ps.executeQuery()).thenReturn(lookupRs);

		final int[] partitionHolder = new int[1];
		doAnswer(inv -> {
					partitionHolder[0] = inv.getArgument(1);
					return null;
				})
				.when(ps)
				.setInt(eq(1), org.mockito.ArgumentMatchers.anyInt());

		when(lookupRs.next()).thenReturn(true);
		when(lookupRs.getInt("block_index")).thenAnswer(inv -> partitionHolder[0] == 52 ? 1 : 2);
		when(lookupRs.getString("sequence_name"))
				.thenAnswer(inv -> partitionHolder[0] == 52 ? "seq_resource_id_p1" : "seq_resource_id_p2");

		Statement st = mock(Statement.class);
		when(conn.createStatement()).thenReturn(st);
		when(st.executeQuery(anyString())).thenAnswer(inv -> {
			String sql = inv.getArgument(0);
			ResultSet nextRs = mock(ResultSet.class);
			when(nextRs.next()).thenReturn(true);
			// Real sequences jump by the full INCREMENT BY per physical nextval() call.
			if (sql.contains("seq_resource_id_p1")) {
				when(nextRs.getLong(1)).thenReturn(p1.addAndGet(ResIdBlockConstants.ALLOCATION_BATCH_SIZE));
			} else {
				when(nextRs.getLong(1)).thenReturn(p2.addAndGet(ResIdBlockConstants.ALLOCATION_BATCH_SIZE));
			}
			return nextRs;
		});
		return conn;
	}

	private static Long runWithPartition(int partitionId, Callable<Long> callable) throws Exception {
		RequestPartitionId previous = HapiTransactionService.getRequestPartitionAssociatedWithThread();
		setPartitionThreadLocal(RequestPartitionId.fromPartitionId(partitionId));
		try {
			return callable.call();
		} finally {
			setPartitionThreadLocal(previous);
		}
	}

	@SuppressWarnings("unchecked")
	private static void setPartitionThreadLocal(RequestPartitionId partitionId) {
		try {
			var field = HapiTransactionService.class.getDeclaredField("ourRequestPartitionThreadLocal");
			field.setAccessible(true);
			ThreadLocal<RequestPartitionId> tl = (ThreadLocal<RequestPartitionId>) field.get(null);
			if (partitionId == null) {
				tl.remove();
			} else {
				tl.set(partitionId);
			}
		} catch (ReflectiveOperationException e) {
			throw new RuntimeException(e);
		}
	}

	private static void clearPartitionThreadLocal() {
		setPartitionThreadLocal(null);
	}
}
