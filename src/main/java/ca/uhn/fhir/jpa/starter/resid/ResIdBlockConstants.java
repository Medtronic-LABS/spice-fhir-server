package ca.uhn.fhir.jpa.starter.resid;

/**
 * Numeric block layout for per-district {@code res_id} allocation.
 *
 * <p>Block index is onboarding order (not {@code district.code}). Each block owns a
 * half-open range {@code [(N-1)*10^11, N*10^11)} with district 1's inclusive minimum
 * raised to {@code 1} so existing production IDs stay untouched.
 *
 * <pre>
 * block 1 (partition 0 + LALMONIRHAT/52): [1, 10^11)
 * block 2:                                [10^11, 2*10^11)
 * block N:                                [(N-1)*10^11, N*10^11)
 * </pre>
 */
public final class ResIdBlockConstants {

	/** IDs reserved per onboarding block. */
	public static final long BLOCK_SIZE = 100_000_000_000L; // 10^11

	/**
	 * Ids fetched from Postgres per {@code nextval()} call and cached in memory by
	 * {@link ResIdBlockAllocator}, matching HAPI's own default pooled-optimizer increment
	 * ({@code OptimizableGenerator.INCREMENT_PARAM}). The per-district sequences
	 * ({@code seq_resource_id_pN}) must be created with a matching {@code INCREMENT BY} —
	 * see {@code V2026_08_14_000__Per_District_Res_Id_Blocks.sql} and
	 * {@code onboard_district.sql}.
	 */
	public static final long ALLOCATION_BATCH_SIZE = 50L;

	/** Hibernate / HAPI generator name for {@code hfj_resource.res_id}. */
	public static final String RESOURCE_ID_GENERATOR = "SEQ_RESOURCE_ID";

	/** Sequence name prefix; full name is {@code seq_resource_id_p{blockIndex}}. */
	public static final String SEQUENCE_NAME_PREFIX = "seq_resource_id_p";

	private ResIdBlockConstants() {}

	public static String sequenceNameForBlock(int blockIndex) {
		if (blockIndex < 1) {
			throw new IllegalArgumentException("block_index must be >= 1, got " + blockIndex);
		}
		return SEQUENCE_NAME_PREFIX + blockIndex;
	}

	/** Inclusive minimum ID for the block. */
	public static long inclusiveMin(int blockIndex) {
		if (blockIndex < 1) {
			throw new IllegalArgumentException("block_index must be >= 1, got " + blockIndex);
		}
		if (blockIndex == 1) {
			return 1L;
		}
		return (blockIndex - 1L) * BLOCK_SIZE;
	}

	/** Inclusive maximum ID for the block ({@code N*10^11 - 1}). */
	public static long inclusiveMax(int blockIndex) {
		if (blockIndex < 1) {
			throw new IllegalArgumentException("block_index must be >= 1, got " + blockIndex);
		}
		return blockIndex * BLOCK_SIZE - 1L;
	}

	public static boolean isInBlock(int blockIndex, long id) {
		return id >= inclusiveMin(blockIndex) && id <= inclusiveMax(blockIndex);
	}
}
