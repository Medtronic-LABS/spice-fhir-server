package ca.uhn.fhir.jpa.starter.common;

import ca.uhn.fhir.interceptor.api.Hook;
import ca.uhn.fhir.interceptor.api.HookParams;
import ca.uhn.fhir.interceptor.api.Pointcut;
import ca.uhn.fhir.interceptor.executor.InterceptorService;
import ca.uhn.fhir.interceptor.model.ReadPartitionIdRequestDetails;
import ca.uhn.fhir.interceptor.model.RequestPartitionId;
import ca.uhn.fhir.jpa.model.config.PartitionSettings;
import ca.uhn.fhir.jpa.model.config.PartitionSettings.CrossPartitionReferenceMode;
import ca.uhn.fhir.jpa.searchparam.SearchParameterMap;
import ca.uhn.fhir.rest.api.RestOperationTypeEnum;
import ca.uhn.fhir.rest.api.server.RequestDetails;
import ca.uhn.fhir.rest.param.ReferenceParam;
import ca.uhn.fhir.rest.param.TokenParam;
import ca.uhn.fhir.rest.server.interceptor.partition.RequestTenantPartitionInterceptor;
import ca.uhn.fhir.rest.server.servlet.ServletRequestDetails;
import ca.uhn.fhir.util.ReflectionUtil;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.lang.reflect.Method;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class DistrictScopedTenantPartitionInterceptorTest {

	private static final String DISTRICT = "52";

	private PartitionSettings myPartitionSettings;
	private DistrictScopedTenantPartitionInterceptor myInterceptor;

	@BeforeEach
	void setUp() {
		myPartitionSettings = new PartitionSettings();
		myPartitionSettings.setPartitioningEnabled(true);
		myPartitionSettings.setDefaultPartitionId(0);
		myPartitionSettings.setAllowReferencesAcrossPartitions(CrossPartitionReferenceMode.ALLOWED_UNQUALIFIED);
		myInterceptor = new DistrictScopedTenantPartitionInterceptor();
		myInterceptor.setPartitionSettings(myPartitionSettings);
	}

	@Test
	void hapiBaseInterceptor_widensReferenceSearchToAllPartitions() {
		// Documents the HAPI 8.10 behaviour this class exists to override (UHIS-3050).
		RequestTenantPartitionInterceptor hapi = new RequestTenantPartitionInterceptor();
		hapi.setPartitionSettings(myPartitionSettings);

		RequestPartitionId partition = hapi.partitionIdentifyRead(searchRequest(DISTRICT), referenceSearch());

		assertThat(partition.isAllPartitions()).isTrue();
	}

	@Test
	void referenceSearch_staysOnUrlDistrict() {
		RequestPartitionId partition = myInterceptor.partitionIdentifyRead(searchRequest(DISTRICT), referenceSearch());

		assertThat(partition.isAllPartitions()).isFalse();
		assertThat(partition.getPartitionNames()).containsExactly(DISTRICT);
	}

	@Test
	void referenceAndTokenSearch_staysOnUrlDistrict() {
		SearchParameterMap params = new SearchParameterMap();
		params.add("participant", new ReferenceParam("RelatedPerson/3901126"));
		params.add("identifier", new TokenParam("http://spice-uhis.org/identifierencounter-type", "ANC"));

		RequestPartitionId partition = myInterceptor.partitionIdentifyRead(
				searchRequest(DISTRICT), ReadPartitionIdRequestDetails.forSearchType("Encounter", params, null));

		assertThat(partition.getPartitionNames()).containsExactly(DISTRICT);
	}

	@Test
	void practitionerReferenceSearch_staysOnUrlDistrict() {
		SearchParameterMap params = new SearchParameterMap();
		params.add("participant", new ReferenceParam("Practitioner/3669010"));

		RequestPartitionId partition = myInterceptor.partitionIdentifyRead(
				searchRequest(DISTRICT), ReadPartitionIdRequestDetails.forSearchType("Encounter", params, null));

		assertThat(partition.getPartitionNames()).containsExactly(DISTRICT);
	}

	@Test
	void searchWithoutReference_usesUrlDistrict() {
		SearchParameterMap params = new SearchParameterMap();
		params.add("identifier", new TokenParam("http://spice-uhis.org/identifierencounter-type", "ANC"));

		RequestPartitionId partition = myInterceptor.partitionIdentifyRead(
				searchRequest(DISTRICT), ReadPartitionIdRequestDetails.forSearchType("Encounter", params, null));

		assertThat(partition.getPartitionNames()).containsExactly(DISTRICT);
	}

	@Test
	void allTenant_stillMapsToAllPartitions() {
		RequestPartitionId partition = myInterceptor.partitionIdentifyRead(searchRequest("_ALL"), referenceSearch());

		assertThat(partition.isAllPartitions()).isTrue();
	}

	@Test
	void readHook_isRegisteredOnlyOnce() {
		long readHooks = ReflectionUtil.getDeclaredMethods(DistrictScopedTenantPartitionInterceptor.class, false).stream()
				.map(method -> method.getAnnotation(Hook.class))
				.filter(hook -> hook != null && hook.value() == Pointcut.STORAGE_PARTITION_IDENTIFY_READ)
				.count();
		Method readHook = ReflectionUtil.getDeclaredMethods(DistrictScopedTenantPartitionInterceptor.class, false).stream()
				.filter(method -> method.getName().equals("partitionIdentifyRead"))
				.findFirst()
				.orElseThrow();

		assertThat(readHooks).isEqualTo(1);
		assertThat(readHook.getDeclaringClass()).isEqualTo(DistrictScopedTenantPartitionInterceptor.class);
	}

	@Test
	void interceptorChain_scopesReferenceSearchToDistrictAndKeepsSharedTypesOnDefault() {
		InterceptorService interceptorService = new InterceptorService();
		interceptorService.registerInterceptor(new SharedTypeDefaultPartitionInterceptor(myPartitionSettings));
		interceptorService.registerInterceptor(myInterceptor);

		RequestPartitionId encounterSearch = callReadHook(interceptorService, searchRequest(DISTRICT), referenceSearch());

		SearchParameterMap practitionerParams = new SearchParameterMap();
		practitionerParams.add("_id", new TokenParam("3669010"));
		RequestPartitionId practitionerSearch = callReadHook(
				interceptorService,
				searchRequest(DISTRICT),
				ReadPartitionIdRequestDetails.forSearchType("Practitioner", practitionerParams, null));

		assertThat(encounterSearch.getPartitionNames()).containsExactly(DISTRICT);
		assertThat(practitionerSearch.getPartitionIds()).containsExactly(0);
	}

	private static RequestPartitionId callReadHook(
			InterceptorService theInterceptorService,
			RequestDetails theRequestDetails,
			ReadPartitionIdRequestDetails theDetails) {
		HookParams params = new HookParams()
				.add(RequestDetails.class, theRequestDetails)
				.add(ServletRequestDetails.class, null)
				.add(ReadPartitionIdRequestDetails.class, theDetails);
		return (RequestPartitionId) theInterceptorService.callHooksAndReturnObject(
				Pointcut.STORAGE_PARTITION_IDENTIFY_READ, params);
	}

	private static RequestDetails searchRequest(String theTenantId) {
		RequestDetails requestDetails = mock(RequestDetails.class);
		when(requestDetails.getTenantId()).thenReturn(theTenantId);
		when(requestDetails.getRestOperationType()).thenReturn(RestOperationTypeEnum.SEARCH_TYPE);
		return requestDetails;
	}

	private static ReadPartitionIdRequestDetails referenceSearch() {
		SearchParameterMap params = new SearchParameterMap();
		params.add("participant", new ReferenceParam("RelatedPerson/3901126"));
		return ReadPartitionIdRequestDetails.forSearchType("Encounter", params, null);
	}
}
