package ca.uhn.fhir.jpa.starter.common;

import ca.uhn.fhir.interceptor.model.ReadPartitionIdRequestDetails;
import ca.uhn.fhir.interceptor.model.RequestPartitionId;
import ca.uhn.fhir.jpa.model.config.PartitionSettings;
import ca.uhn.fhir.rest.api.server.RequestDetails;
import org.hl7.fhir.r4.model.Location;
import org.hl7.fhir.r4.model.Organization;
import org.hl7.fhir.r4.model.Patient;
import org.hl7.fhir.r4.model.Practitioner;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class SharedTypeDefaultPartitionInterceptorTest {

	private SharedTypeDefaultPartitionInterceptor myInterceptor;
	private PartitionSettings myPartitionSettings;

	@BeforeEach
	void setUp() {
		myPartitionSettings = new PartitionSettings();
		myPartitionSettings.setPartitioningEnabled(true);
		myPartitionSettings.setDefaultPartitionId(0);
		myInterceptor = new SharedTypeDefaultPartitionInterceptor(myPartitionSettings);
	}

	@Test
	void create_pinsSharedTypesToDefaultPartition() {
		RequestDetails rd = mock(RequestDetails.class);
		RequestPartitionId practitioner = myInterceptor.partitionIdentifyCreate(new Practitioner(), rd);
		RequestPartitionId organization = myInterceptor.partitionIdentifyCreate(new Organization(), rd);

		assertThat(practitioner.getPartitionIds()).containsExactly(0);
		assertThat(organization.getPartitionIds()).containsExactly(0);
	}

	@Test
	void create_defersClinicalTypesToRequestTenantInterceptor() {
		RequestDetails rd = mock(RequestDetails.class);
		assertThat(myInterceptor.partitionIdentifyCreate(new Patient(), rd)).isNull();
	}

	@Test
	void read_pinsSharedResourceTypeToDefaultPartition() {
		RequestDetails rd = mock(RequestDetails.class);
		ReadPartitionIdRequestDetails details = mock(ReadPartitionIdRequestDetails.class);
		when(details.getResourceType()).thenReturn("Organization");

		RequestPartitionId partition = myInterceptor.partitionIdentifyRead(rd, details);
		assertThat(partition.getPartitionIds()).containsExactly(0);
	}

	@Test
	void read_defersClinicalResourceType() {
		RequestDetails rd = mock(RequestDetails.class);
		ReadPartitionIdRequestDetails details = mock(ReadPartitionIdRequestDetails.class);
		when(details.getResourceType()).thenReturn("Patient");

		assertThat(myInterceptor.partitionIdentifyRead(rd, details)).isNull();
	}

	@Test
	void create_defersLocationToRequestTenantInterceptor() {
		RequestDetails rd = mock(RequestDetails.class);
		assertThat(myInterceptor.partitionIdentifyCreate(new Location(), rd)).isNull();
	}

	@Test
	void read_defersLocationToRequestTenantInterceptor() {
		RequestDetails rd = mock(RequestDetails.class);
		ReadPartitionIdRequestDetails details = mock(ReadPartitionIdRequestDetails.class);
		when(details.getResourceType()).thenReturn("Location");

		assertThat(myInterceptor.partitionIdentifyRead(rd, details)).isNull();
	}
}
