package ca.uhn.fhir.jpa.starter.common;

import ca.uhn.fhir.interceptor.model.RequestPartitionId;
import ca.uhn.fhir.jpa.model.config.PartitionSettings;
import ca.uhn.fhir.rest.api.server.RequestDetails;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;

class SinglePartitionInterceptorTest {

	private SinglePartitionInterceptor myInterceptor;

	@BeforeEach
	void setUp() {
		PartitionSettings partitionSettings = new PartitionSettings();
		partitionSettings.setPartitioningEnabled(true);
		partitionSettings.setDefaultPartitionId(0);
		myInterceptor = new SinglePartitionInterceptor(partitionSettings);
	}

	@Test
	void partitionIdentifyAny_alwaysReturnsDefaultPartition() {
		RequestDetails rd = mock(RequestDetails.class);

		RequestPartitionId partition = myInterceptor.partitionIdentifyAny(rd);

		assertThat(partition.getPartitionIds()).containsExactly(0);
	}

	@Test
	void partitionIdentifyAny_respectsConfiguredDefaultPartitionId() {
		PartitionSettings partitionSettings = new PartitionSettings();
		partitionSettings.setPartitioningEnabled(true);
		partitionSettings.setDefaultPartitionId(7);
		SinglePartitionInterceptor interceptor = new SinglePartitionInterceptor(partitionSettings);

		RequestPartitionId partition = interceptor.partitionIdentifyAny(mock(RequestDetails.class));

		assertThat(partition.getPartitionIds()).containsExactly(7);
	}
}
