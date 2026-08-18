package ca.uhn.fhir.jpa.starter.resid;

/**
 * Immutable mapping from a HAPI {@code partition_id} (district BBS code, or 0 for
 * default/shared) to its onboarding {@code block_index} and Postgres sequence.
 */
public final class ResIdBlockAssignment {

	private final int partitionId;
	private final int blockIndex;
	private final String sequenceName;

	public ResIdBlockAssignment(int partitionId, int blockIndex, String sequenceName) {
		this.partitionId = partitionId;
		this.blockIndex = blockIndex;
		this.sequenceName = sequenceName;
	}

	public int getPartitionId() {
		return partitionId;
	}

	public int getBlockIndex() {
		return blockIndex;
	}

	public String getSequenceName() {
		return sequenceName;
	}
}
