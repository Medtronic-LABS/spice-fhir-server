package ca.uhn.fhir.jpa.starter.resid;

import ca.uhn.fhir.jpa.starter.AppProperties;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

import javax.sql.DataSource;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.mock;

/**
 * {@link HapiSequenceStyleGenerator} delegates its {@code BulkInsertionCapableIdentifierGenerator}
 * methods straight to the wrapped generator's legacy sequence, bypassing
 * {@link DistrictResIdSequenceMassager} entirely. That path is only reachable through HAPI's
 * {@code $import} operation, gated by {@code bulk_import_enabled}. These tests assert the
 * fail-fast startup guard rather than allowing that combination to silently reopen the
 * cross-district res_id collision risk.
 */
class ResIdBlockConfigurationTest {

	@AfterEach
	void tearDown() {
		ResIdBlockDataSourceHolder.clear();
	}

	@Test
	void bulkImportEnabled_withPerDistrictBlocks_refusesToStart() {
		AppProperties appProperties = perDistrictBlocksEnabledProperties();
		appProperties.setBulk_import_enabled(true);

		assertThatThrownBy(() -> new ResIdBlockConfiguration(mock(DataSource.class), appProperties))
				.isInstanceOf(IllegalStateException.class)
				.hasMessageContaining("bulk_import_enabled");
	}

	@Test
	void bulkImportDisabled_withPerDistrictBlocks_startsCleanly() {
		AppProperties appProperties = perDistrictBlocksEnabledProperties();
		appProperties.setBulk_import_enabled(false);

		new ResIdBlockConfiguration(mock(DataSource.class), appProperties);

		assertThat(ResIdBlockDataSourceHolder.getDataSource()).isNotNull();
	}

	@Test
	void perDistrictBlocksDisabled_bulkImportEnabled_startsCleanly() {
		AppProperties appProperties = new AppProperties();
		appProperties.setPartitioning(null); // per-district blocks off
		appProperties.setBulk_import_enabled(true);

		new ResIdBlockConfiguration(mock(DataSource.class), appProperties);

		assertThat(ResIdBlockDataSourceHolder.getDataSource()).isNull();
	}

	@Test
	void singlePartitionMode_withPerDistrictBlocksEnabled_refusesToStart() {
		AppProperties appProperties = perDistrictBlocksEnabledProperties();
		appProperties.getPartitioning().setRequest_tenant_partitioning_mode(false);
		appProperties.getPartitioning().setPatient_id_partitioning_mode(false);

		assertThatThrownBy(() -> new ResIdBlockConfiguration(mock(DataSource.class), appProperties))
				.isInstanceOf(IllegalStateException.class)
				.hasMessageContaining("per_district_res_id_blocks_enabled=true is unnecessary in single-partition mode");
	}

	@Test
	void singlePartitionMode_withPerDistrictBlocksDisabled_startsCleanly() {
		AppProperties appProperties = perDistrictBlocksEnabledProperties();
		appProperties.getPartitioning().setRequest_tenant_partitioning_mode(false);
		appProperties.getPartitioning().setPatient_id_partitioning_mode(false);
		appProperties.getPartitioning().setPer_district_res_id_blocks_enabled(false);

		new ResIdBlockConfiguration(mock(DataSource.class), appProperties);

		assertThat(ResIdBlockDataSourceHolder.getDataSource()).isNull();
	}

	private static AppProperties perDistrictBlocksEnabledProperties() {
		AppProperties appProperties = new AppProperties();
		AppProperties.Partitioning partitioning = new AppProperties.Partitioning();
		partitioning.setEnabled(true);
		partitioning.setPer_district_res_id_blocks_enabled(true);
		appProperties.setPartitioning(partitioning);
		return appProperties;
	}
}
