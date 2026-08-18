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
}
