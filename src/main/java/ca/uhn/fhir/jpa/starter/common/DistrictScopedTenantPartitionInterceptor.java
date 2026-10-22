package ca.uhn.fhir.jpa.starter.common;

import ca.uhn.fhir.interceptor.api.Hook;
import ca.uhn.fhir.interceptor.api.Interceptor;
import ca.uhn.fhir.interceptor.api.Pointcut;
import ca.uhn.fhir.interceptor.model.ReadPartitionIdRequestDetails;
import ca.uhn.fhir.interceptor.model.RequestPartitionId;
import ca.uhn.fhir.rest.api.server.RequestDetails;
import ca.uhn.fhir.rest.server.interceptor.partition.RequestTenantPartitionInterceptor;

/**
 * Request-tenant partition interceptor that keeps every read/search scoped to the URL-path
 * district ({@code /fhir/{district}/...}), including searches with reference parameters.
 *
 * <p>HAPI's {@link RequestTenantPartitionInterceptor#partitionIdentifyRead} widens a whole
 * {@code SEARCH_TYPE} request to {@link RequestPartitionId#allPartitions()} whenever unqualified
 * cross-partition references are allowed and the search contains an unchained reference
 * parameter ({@code participant=}, {@code subject=}, {@code performer=}, ...). The generated SQL
 * then carries no {@code PARTITION_ID} predicate on any joined table, so Postgres plans and locks
 * every {@code hfj_*_pNN} partition. That was 82-87% of DB load during the RMNCH migration drain
 * (UHIS-3039 / UHIS-3050).
 *
 * <p>Widening is unnecessary here: every clinical write lands in the URL district, and
 * {@code HFJ_RES_LINK.PARTITION_ID} is always the source resource's partition. Reference
 * <em>targets</em> in other partitions (Practitioner/Organization on the default partition, see
 * {@link SharedTypeDefaultPartitionInterceptor}) are still resolved by HAPI's
 * {@code ResourceLinkPredicateBuilder}, because {@code allow_references_across_partitions}
 * stays enabled.
 *
 * <p>Do not "fix" the search scope by disabling {@code allow_references_across_partitions}
 * instead: target ids would then only be resolved in the request district, so every search
 * by a Practitioner/Organization reference (dashboards, member assessment history) silently
 * returns no results.
 *
 * <p>The {@code _ALL} tenant still maps to all partitions via
 * {@link #extractPartitionIdFromRequest(RequestDetails)}. HAPI scans hook methods
 * subclass-first by name and parameter types, so this override replaces the inherited
 * read hook rather than registering a second one.
 */
@Interceptor
public class DistrictScopedTenantPartitionInterceptor extends RequestTenantPartitionInterceptor {

	/**
	 * Resolves the partition for reads and searches from the URL tenant only, without widening
	 * searches that contain reference parameters.
	 *
	 * @param theRequestDetails the incoming request
	 * @param theDetails        read details (unused; the tenant alone decides the partition)
	 * @return the URL-path tenant partition, or all partitions for the {@code _ALL} tenant
	 */
	@Override
	@Hook(Pointcut.STORAGE_PARTITION_IDENTIFY_READ)
	public RequestPartitionId partitionIdentifyRead(
			RequestDetails theRequestDetails, ReadPartitionIdRequestDetails theDetails) {
		return extractPartitionIdFromRequest(theRequestDetails);
	}
}
