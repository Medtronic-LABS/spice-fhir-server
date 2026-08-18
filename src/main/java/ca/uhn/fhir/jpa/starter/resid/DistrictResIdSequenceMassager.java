package ca.uhn.fhir.jpa.starter.resid;

import ca.uhn.fhir.interceptor.model.RequestPartitionId;
import ca.uhn.fhir.jpa.dao.tx.HapiTransactionService;
import ca.uhn.fhir.jpa.util.ISequenceValueMassager;
import ca.uhn.fhir.rest.server.exceptions.InternalErrorException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * HAPI {@link ISequenceValueMassager} that selects a per-district Postgres sequence for
 * {@code SEQ_RESOURCE_ID} based on the active {@link RequestPartitionId}.
 *
 * <p>Instantiated by Hibernate via reflection — keep a public no-arg constructor.
 * Other generators (history, search indexes, …) return {@code null} so HAPI's default
 * sequences continue to apply.
 *
 * <p>Never falls back to the legacy global {@code seq_resource_id}.
 */
public class DistrictResIdSequenceMassager implements ISequenceValueMassager {

	private static final Logger ourLog = LoggerFactory.getLogger(DistrictResIdSequenceMassager.class);

	private final ResIdBlockAllocator allocator;

	public DistrictResIdSequenceMassager() {
		this(new ResIdBlockAllocator());
	}

	DistrictResIdSequenceMassager(ResIdBlockAllocator allocator) {
		this.allocator = allocator;
	}

	@Override
	public Long generate(String theGeneratorName) {
		if (!ResIdBlockConstants.RESOURCE_ID_GENERATOR.equals(theGeneratorName)) {
			return null;
		}

		RequestPartitionId partitionId = HapiTransactionService.getRequestPartitionAssociatedWithThread();
		if (partitionId == null) {
			throw new InternalErrorException(
					"No request partition on thread while allocating res_id; refusing to use the global sequence");
		}

		Integer partition = partitionId.getFirstPartitionIdOrNull();
		if (partition == null) {
			// Default partition may be represented without an explicit id in some call paths;
			// UHIS database-partition mode uses 0 for shared/reference types.
			if (partitionId.isDefaultPartition()) {
				partition = 0;
			} else {
				throw new InternalErrorException(
						"Active RequestPartitionId has no partition id while allocating res_id: " + partitionId);
			}
		}

		long id = allocator.nextResId(partition);
		ourLog.trace("Allocated res_id {} from partition {}", id, partition);
		return id;
	}

	@Override
	public Long massage(String theGeneratorName, Long theId) {
		if (ResIdBlockConstants.RESOURCE_ID_GENERATOR.equals(theGeneratorName)) {
			// generate() must always handle SEQ_RESOURCE_ID; reaching massage means a bug.
			throw new InternalErrorException(
					"SEQ_RESOURCE_ID must be allocated via DistrictResIdSequenceMassager.generate(); "
							+ "refusing to massage global sequence value "
							+ theId);
		}
		return theId;
	}
}
