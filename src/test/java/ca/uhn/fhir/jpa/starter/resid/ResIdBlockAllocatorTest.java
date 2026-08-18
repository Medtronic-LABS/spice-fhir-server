package ca.uhn.fhir.jpa.starter.resid;

import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.LongSupplier;
import java.util.stream.LongStream;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Unit tests for {@link ResIdBlockAllocator.PartitionIdRange}, the in-memory batching cursor
 * that lets one physical {@code nextval()} call cover
 * {@link ResIdBlockConstants#ALLOCATION_BATCH_SIZE} resource creates instead of one call per
 * resource. {@code refill} here stands in for a real Postgres sequence configured with a
 * matching {@code INCREMENT BY} — each invocation is expected to jump by the batch size, the
 * same way a real sequence's {@code nextval()} does.
 */
class ResIdBlockAllocatorTest {

	private static final int BATCH = (int) ResIdBlockConstants.ALLOCATION_BATCH_SIZE;

	@Test
	void handsOutWholeBatchFromOneRefill() {
		ResIdBlockAllocator.PartitionIdRange range = new ResIdBlockAllocator.PartitionIdRange();
		AtomicInteger refillCount = new AtomicInteger();
		AtomicLong dbSeq = new AtomicLong(1000L - ResIdBlockConstants.ALLOCATION_BATCH_SIZE);
		LongSupplier refill = () -> {
			refillCount.incrementAndGet();
			return dbSeq.addAndGet(ResIdBlockConstants.ALLOCATION_BATCH_SIZE);
		};

		Set<Long> ids = new HashSet<>();
		for (int i = 0; i < BATCH; i++) {
			ids.add(range.next(refill, 1));
		}

		assertThat(refillCount.get()).isEqualTo(1);
		assertThat(ids).containsExactlyInAnyOrderElementsOf(
				LongStream.range(1000L, 1000L + BATCH).boxed().toList());
	}

	@Test
	void refillsExactlyOnceMoreAfterBatchExhausted() {
		ResIdBlockAllocator.PartitionIdRange range = new ResIdBlockAllocator.PartitionIdRange();
		AtomicInteger refillCount = new AtomicInteger();
		AtomicLong dbSeq = new AtomicLong(1000L - ResIdBlockConstants.ALLOCATION_BATCH_SIZE);
		LongSupplier refill = () -> {
			refillCount.incrementAndGet();
			return dbSeq.addAndGet(ResIdBlockConstants.ALLOCATION_BATCH_SIZE);
		};

		for (int i = 0; i < BATCH; i++) {
			range.next(refill, 1);
		}
		assertThat(refillCount.get()).isEqualTo(1);

		long next = range.next(refill, 1);
		assertThat(refillCount.get()).isEqualTo(2);
		assertThat(next).isEqualTo(1000L + BATCH);
	}

	@Test
	void ceilingIsClampedAtBlockBoundary_neverHandsOutNextBlocksIds() {
		ResIdBlockAllocator.PartitionIdRange range = new ResIdBlockAllocator.PartitionIdRange();
		long blockMax = ResIdBlockConstants.inclusiveMax(1); // 99_999_999_999
		// Only 11 valid ids remain in block 1 — far fewer than a full batch, so the naive
		// "lo + BATCH - 1" ceiling would spill 39 ids into block 2's numeric range.
		long lo = blockMax - 10;
		AtomicInteger refillCount = new AtomicInteger();
		LongSupplier refill = () -> {
			refillCount.incrementAndGet();
			return lo;
		};

		for (long expected = lo; expected <= blockMax; expected++) {
			long id = range.next(refill, 1);
			assertThat(id).isEqualTo(expected);
			assertThat(ResIdBlockConstants.isInBlock(1, id))
					.as("id %s must stay inside block 1", id)
					.isTrue();
		}
		assertThat(refillCount.get()).as("all 11 ids came from the single batch").isEqualTo(1);

		// Exhausting right at the clamp must force a fresh refill, not silently keep handing
		// out cursor values past the block's inclusive max.
		range.next(refill, 1);
		assertThat(refillCount.get()).as("clamp forced a second refill instead of overrunning").isEqualTo(2);
	}

	@Test
	void concurrentAccess_noDuplicates_andRefillCountMatchesBatchMath() throws Exception {
		ResIdBlockAllocator.PartitionIdRange range = new ResIdBlockAllocator.PartitionIdRange();
		AtomicInteger refillCount = new AtomicInteger();
		AtomicLong dbSeq = new AtomicLong(-ResIdBlockConstants.ALLOCATION_BATCH_SIZE);
		LongSupplier refill = () -> {
			refillCount.incrementAndGet();
			return dbSeq.addAndGet(ResIdBlockConstants.ALLOCATION_BATCH_SIZE);
		};

		int totalCalls = 500;
		ExecutorService pool = Executors.newFixedThreadPool(8);
		List<Callable<Long>> tasks = new ArrayList<>();
		for (int i = 0; i < totalCalls; i++) {
			tasks.add(() -> range.next(refill, 1));
		}
		List<Future<Long>> futures = pool.invokeAll(tasks);
		pool.shutdown();

		Set<Long> ids = new HashSet<>();
		for (Future<Long> f : futures) {
			assertThat(ids.add(f.get())).isTrue();
		}
		assertThat(ids).hasSize(totalCalls);
		assertThat(refillCount.get()).isEqualTo((totalCalls + BATCH - 1) / BATCH);
	}
}
