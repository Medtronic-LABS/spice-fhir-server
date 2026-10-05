package ca.uhn.fhir.jpa.starter.common;

import ca.uhn.fhir.interceptor.api.Hook;
import ca.uhn.fhir.interceptor.api.Interceptor;
import ca.uhn.fhir.interceptor.api.Pointcut;
import ca.uhn.fhir.interceptor.model.RequestPartitionId;
import ca.uhn.fhir.jpa.model.config.PartitionSettings;
import ca.uhn.fhir.rest.api.server.RequestDetails;

/**
 * Pins every request to {@link PartitionSettings#getDefaultPartitionId()} (partition 0).
 *
 * <p>Registered instead of {@link SharedTypeDefaultPartitionInterceptor} +
 * {@code RequestTenantPartitionInterceptor} when {@code hapi.fhir.partitioning.enabled=true}
 * but {@code request_tenant_partitioning_mode=false} (UHIS-2621/UHIS-2622): the installation
 * runs on the same district-partitioned schema (partition_id is NOT NULL and a Postgres
 * physical partition key, so it can't be left unset), but has only one conceptual
 * partition — no per-district URL routing, no district onboarding required.
 *
 * <p>{@code STORAGE_PARTITION_IDENTIFY_ANY} is HAPI's catch-all pointcut: it is consulted
 * whenever a more specific pointcut (CREATE, READ, ...) returns no answer, so a single hook
 * here covers every operation.
 */
@Interceptor
public class SinglePartitionInterceptor {

	private final PartitionSettings myPartitionSettings;

	public SinglePartitionInterceptor(PartitionSettings thePartitionSettings) {
		myPartitionSettings = thePartitionSettings;
	}

	@Hook(Pointcut.STORAGE_PARTITION_IDENTIFY_ANY)
	public RequestPartitionId partitionIdentifyAny(RequestDetails theRequestDetails) {
		return RequestPartitionId.defaultPartition(myPartitionSettings);
	}
}
