package ca.uhn.fhir.jpa.starter.resid;

import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class ResIdBlockConstantsTest {

	@Test
	void block1_range() {
		assertThat(ResIdBlockConstants.inclusiveMin(1)).isEqualTo(1L);
		assertThat(ResIdBlockConstants.inclusiveMax(1)).isEqualTo(99_999_999_999L);
		assertThat(ResIdBlockConstants.isInBlock(1, 1)).isTrue();
		assertThat(ResIdBlockConstants.isInBlock(1, 100)).isTrue();
		assertThat(ResIdBlockConstants.isInBlock(1, 99_999_999_999L)).isTrue();
		assertThat(ResIdBlockConstants.isInBlock(1, 100_000_000_000L)).isFalse();
	}

	@Test
	void block2_range() {
		assertThat(ResIdBlockConstants.inclusiveMin(2)).isEqualTo(100_000_000_000L);
		assertThat(ResIdBlockConstants.inclusiveMax(2)).isEqualTo(199_999_999_999L);
		assertThat(ResIdBlockConstants.isInBlock(2, 100_000_000_000L)).isTrue();
		assertThat(ResIdBlockConstants.isInBlock(2, 1)).isFalse();
		assertThat(ResIdBlockConstants.isInBlock(2, 200_000_000_000L)).isFalse();
	}

	@Test
	void sequenceName_followsConvention() {
		assertThat(ResIdBlockConstants.sequenceNameForBlock(1)).isEqualTo("seq_resource_id_p1");
		assertThat(ResIdBlockConstants.sequenceNameForBlock(2)).isEqualTo("seq_resource_id_p2");
	}

	@Test
	void invalidBlockIndex_rejected() {
		assertThatThrownBy(() -> ResIdBlockConstants.inclusiveMin(0))
				.isInstanceOf(IllegalArgumentException.class);
		assertThatThrownBy(() -> ResIdBlockConstants.sequenceNameForBlock(0))
				.isInstanceOf(IllegalArgumentException.class);
	}

	@Test
	void blocksDoNotOverlap() {
		for (int a = 1; a <= 5; a++) {
			for (int b = a + 1; b <= 5; b++) {
				long aMax = ResIdBlockConstants.inclusiveMax(a);
				long bMin = ResIdBlockConstants.inclusiveMin(b);
				assertThat(aMax).isLessThan(bMin);
			}
		}
	}
}
