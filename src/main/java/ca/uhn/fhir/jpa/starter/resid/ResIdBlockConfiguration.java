package ca.uhn.fhir.jpa.starter.resid;

import ca.uhn.fhir.jpa.starter.AppProperties;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.context.annotation.Configuration;

import javax.sql.DataSource;

/**
 * Publishes the JDBC {@link DataSource} to {@link ResIdBlockDataSourceHolder} when
 * per-district res_id blocks are enabled.
 */
@Configuration
public class ResIdBlockConfiguration {

	private static final Logger ourLog = LoggerFactory.getLogger(ResIdBlockConfiguration.class);

	public ResIdBlockConfiguration(DataSource dataSource, AppProperties appProperties) {
		if (isPerDistrictResIdBlocksEnabled(appProperties)) {
			// HAPI's BulkInsertionCapableIdentifierGenerator path (HapiSequenceStyleGenerator#
			// supportsBulkInsertionIdentifierGeneration / determineBulkInsertionIdentifierGenerationSelectFragment)
			// delegates straight to the wrapped generator and its underlying legacy sequence,
			// bypassing DistrictResIdSequenceMassager entirely. That path is only reachable
			// through the $import operation, which is gated by bulk_import_enabled — refuse to
			// start rather than silently reopen the cross-district res_id collision risk this
			// feature exists to close.
			if (Boolean.TRUE.equals(appProperties.getBulk_import_enabled())) {
				throw new IllegalStateException(
						"bulk_import_enabled=true is incompatible with per-district res_id blocks: HAPI's "
								+ "bulk-insertion identifier generation path bypasses DistrictResIdSequenceMassager "
								+ "and would allocate res_id from the legacy global sequence. Disable bulk_import_enabled "
								+ "or per_district_res_id_blocks_enabled before starting.");
			}
			if (isSinglePartitionMode(appProperties)) {
				// NB: this does NOT hard-fail on its own - V2026_08_14_000 pre-seeds a
				// uhis_res_id_block row for partition 0 (sharing block 1 / seq_resource_id_p1
				// with partition 52), so DistrictResIdSequenceMassager resolves fine and writes
				// succeed (verified empirically against a from-scratch fresh DB, UHIS-2621).
				// The guard exists anyway: per-district res_id blocks are sharding-prep
				// infrastructure for BRAC's future multi-district rollout (UHIS-2021) that a
				// single-partition install gets no benefit from, and leaving it on ties the
				// install's id allocation to block/sequence semantics shared with a district
				// (52 / LALMONIRHAT) it has nothing to do with. Keep single-partition installs
				// on the plain default SEQ_RESOURCE_ID sequence instead.
				throw new IllegalStateException(
						"per_district_res_id_blocks_enabled=true is unnecessary in single-partition mode "
								+ "(request_tenant_partitioning_mode=false, patient_id_partitioning_mode=false): "
								+ "this install has no districts to shard by, so this BRAC-sharding-prep machinery "
								+ "(and its coupling to the seeded partition-52/LALMONIRHAT block) adds nothing. "
								+ "Set per_district_res_id_blocks_enabled=false to use the plain default sequence, "
								+ "or enable request_tenant_partitioning_mode if this installation actually needs "
								+ "per-district partitioning.");
			}
			ResIdBlockDataSourceHolder.setDataSource(dataSource);
			ourLog.info("Per-district res_id blocks enabled; DataSource registered for sequence massager");
		} else {
			ourLog.info("Per-district res_id blocks disabled; using HAPI default SEQ_RESOURCE_ID sequence");
		}
	}

	public static boolean isPerDistrictResIdBlocksEnabled(AppProperties appProperties) {
		if (appProperties.getPartitioning() == null) {
			return false;
		}
		if (!Boolean.TRUE.equals(appProperties.getPartitioning().getEnabled())) {
			return false;
		}
		Boolean flag = appProperties.getPartitioning().getPer_district_res_id_blocks_enabled();
		// Default true when partitioning is on (prod); tests opt out explicitly.
		return flag == null || Boolean.TRUE.equals(flag);
	}

	private static boolean isSinglePartitionMode(AppProperties appProperties) {
		var partitioning = appProperties.getPartitioning();
		return !Boolean.TRUE.equals(partitioning.getPatient_id_partitioning_mode())
				&& !partitioning.isRequest_tenant_partitioning_mode();
	}
}
