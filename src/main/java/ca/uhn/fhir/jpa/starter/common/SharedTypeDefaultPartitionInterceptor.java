package ca.uhn.fhir.jpa.starter.common;

import ca.uhn.fhir.interceptor.api.Hook;
import ca.uhn.fhir.interceptor.api.Interceptor;
import ca.uhn.fhir.interceptor.api.Pointcut;
import ca.uhn.fhir.interceptor.model.ReadPartitionIdRequestDetails;
import ca.uhn.fhir.interceptor.model.RequestPartitionId;
import ca.uhn.fhir.jpa.model.config.PartitionSettings;
import ca.uhn.fhir.rest.api.server.RequestDetails;
import org.hl7.fhir.instance.model.api.IBaseResource;

import java.util.Set;

/**
 * Pins UHIS shared/reference resource types to the default partition (0) under
 * request-tenant partitioning. Returns {@code null} for all other types so
 * {@link ca.uhn.fhir.rest.server.interceptor.partition.RequestTenantPartitionInterceptor}
 * (registered alongside this) continues to assign the URL-path tenant.
 *
 * <p>Matches the Flyway backfill in {@code V2026_08_02_000} and UHIS-1883 scope.
 * HAPI already enforces DEFAULT for its non-partitionable conformance set; this
 * interceptor also covers UHIS directory types (Practitioner, Organization, …)
 * that are partitionable but shared across districts.
 *
 * <p>{@code Location} is deliberately NOT in this set: unlike Practitioner/Organization,
 * every Location fhir-mapper creates (household address, assessment/encounter GPS) belongs
 * to exactly one district, so it's clinical data and must follow the request-tenant
 * partition like Patient/Group/Encounter do.
 *
 * <p>Order is below the default so this runs before the request-tenant interceptor;
 * {@code callHooksAndReturnObject} keeps the first non-null result.
 */
@Interceptor(order = Interceptor.DEFAULT_ORDER - 1)
public class SharedTypeDefaultPartitionInterceptor {

	/**
	 * Types that must live on the default partition. Includes HAPI non-partitionable
	 * conformance resources plus UHIS shared directory types used across districts.
	 */
	static final Set<String> SHARED_OR_REFERENCE_TYPES = Set.of(
			"Practitioner",
			"PractitionerRole",
			"Organization",
			"HealthcareService",
			"CodeSystem",
			"ValueSet",
			"ConceptMap",
			"NamingSystem",
			"StructureDefinition",
			"StructureMap",
			"SearchParameter",
			"OperationDefinition",
			"CompartmentDefinition",
			"CapabilityStatement",
			"TerminologyCapabilities",
			"ImplementationGuide");

	private final PartitionSettings myPartitionSettings;

	public SharedTypeDefaultPartitionInterceptor(PartitionSettings thePartitionSettings) {
		myPartitionSettings = thePartitionSettings;
	}

	@Hook(Pointcut.STORAGE_PARTITION_IDENTIFY_CREATE)
	public RequestPartitionId partitionIdentifyCreate(IBaseResource theResource, RequestDetails theRequestDetails) {
		if (theResource != null && SHARED_OR_REFERENCE_TYPES.contains(theResource.fhirType())) {
			return RequestPartitionId.defaultPartition(myPartitionSettings);
		}
		return null;
	}

	@Hook(Pointcut.STORAGE_PARTITION_IDENTIFY_READ)
	public RequestPartitionId partitionIdentifyRead(
			RequestDetails theRequestDetails, ReadPartitionIdRequestDetails theDetails) {
		if (theDetails != null
				&& theDetails.getResourceType() != null
				&& SHARED_OR_REFERENCE_TYPES.contains(theDetails.getResourceType())) {
			return RequestPartitionId.defaultPartition(myPartitionSettings);
		}
		return null;
	}
}
