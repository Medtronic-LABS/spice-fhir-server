package ca.uhn.fhir.jpa.starter.common;

import ca.uhn.fhir.jpa.api.dao.DaoRegistry;
import ca.uhn.fhir.jpa.model.config.PartitionSettings;
import ca.uhn.fhir.jpa.partition.PartitionManagementProvider;
import ca.uhn.fhir.jpa.searchparam.extractor.ISearchParamExtractor;
import ca.uhn.fhir.jpa.starter.AppProperties;
import ca.uhn.fhir.rest.server.RestfulServer;
import ca.uhn.fhir.storage.TransactionBundleNormalizer;
import ca.uhn.fhir.rest.server.interceptor.partition.RequestTenantPartitionInterceptor;
import org.junit.jupiter.api.Test;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

class PartitionModeConfigurerTest {

	private final AppProperties myAppProperties = mock(AppProperties.class);
	private final AppProperties.Partitioning myPartitioning = new AppProperties.Partitioning();
	private final ISearchParamExtractor mySearchParamExtractor = mock(ISearchParamExtractor.class);
	private final PartitionSettings myPartitionSettings = new PartitionSettings();
	private final RestfulServer myRestfulServer = mock(RestfulServer.class);
	private final PartitionManagementProvider myPartitionManagementProvider = mock(PartitionManagementProvider.class);
	private final DaoRegistry myDaoRegistry = mock(DaoRegistry.class);
	private final TransactionBundleNormalizer myTransactionBundleNormalizer = mock(TransactionBundleNormalizer.class);

	private void configure() {
		when(myAppProperties.getPartitioning()).thenReturn(myPartitioning);
		new PartitionModeConfigurer(
				myAppProperties,
				mySearchParamExtractor,
				myPartitionSettings,
				myRestfulServer,
				myPartitionManagementProvider,
				myDaoRegistry,
				myTransactionBundleNormalizer);
	}

	@Test
	void requestTenantMode_registersSharedTypeAndTenantInterceptors() {
		myPartitioning.setPatient_id_partitioning_mode(false);
		myPartitioning.setRequest_tenant_partitioning_mode(true);

		configure();

		verify(myRestfulServer).registerInterceptor(any(SharedTypeDefaultPartitionInterceptor.class));
		verify(myRestfulServer).registerInterceptor(any(DistrictScopedTenantPartitionInterceptor.class));
		verify(myRestfulServer, never()).registerInterceptor(any(SinglePartitionInterceptor.class));
	}

	@Test
	void neitherPatientIdNorRequestTenantMode_registersSinglePartitionInterceptor() {
		myPartitioning.setPatient_id_partitioning_mode(false);
		myPartitioning.setRequest_tenant_partitioning_mode(false);

		configure();

		verify(myRestfulServer).registerInterceptor(any(SinglePartitionInterceptor.class));
		verify(myRestfulServer, never()).registerInterceptor(any(SharedTypeDefaultPartitionInterceptor.class));
		verify(myRestfulServer, never()).registerInterceptor(any(RequestTenantPartitionInterceptor.class));
	}

	@Test
	void singlePartitionMode_stillRegistersPartitionManagementProvider() {
		myPartitioning.setPatient_id_partitioning_mode(false);
		myPartitioning.setRequest_tenant_partitioning_mode(false);

		configure();

		verify(myRestfulServer).registerProviders(myPartitionManagementProvider);
	}
}
