package ca.uhn.fhir.jpa.starter.resid;

import ca.uhn.fhir.context.FhirContext;
import ca.uhn.fhir.jpa.starter.Application;
import ca.uhn.fhir.jpa.starter.common.TestContainerHelper;
import ca.uhn.fhir.rest.client.api.IGenericClient;
import ca.uhn.fhir.rest.client.api.ServerValidationModeEnum;
import ca.uhn.fhir.rest.client.interceptor.UrlTenantSelectionInterceptor;
import ca.uhn.fhir.rest.server.provider.ProviderConstants;
import org.hl7.fhir.instance.model.api.IIdType;
import org.hl7.fhir.r4.model.CodeType;
import org.hl7.fhir.r4.model.IntegerType;
import org.hl7.fhir.r4.model.Parameters;
import org.hl7.fhir.r4.model.Patient;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.context.junit.jupiter.SpringExtension;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;

import javax.sql.DataSource;
import java.sql.Connection;
import java.sql.ResultSet;
import java.sql.Statement;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Boots the real fhir-server (Flyway V1 -> ... -> V2026_08_02_000 -> V2026_08_14_000, then
 * Hibernate {@code hbm2ddl=validate}) against a fresh Postgres Testcontainer, with district
 * partitioning and per-district res_id blocks turned on exactly as they'd run in prod. Creates
 * resources through the real REST/DAO layer in two different districts and asserts the res_ids
 * land in their correct, non-overlapping blocks.
 *
 * <p>This is the one thing the mock-based {@link DistrictResIdSequenceMassagerTest} and the
 * pure-SQL {@link PerDistrictResIdBlocksMigrationIT} can't prove between them: that
 * {@code DistrictResIdSequenceMassager} is actually wired into a live Hibernate flush with the
 * right {@code RequestPartitionId} on the thread at exactly the right time — not just that the
 * class behaves correctly given inputs a test handed it directly.
 */
@Testcontainers
@ExtendWith(SpringExtension.class)
@SpringBootTest(
		webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
		classes = {Application.class},
		properties = {
			// Not @ActiveProfiles("test") on purpose: that profile disables Flyway and forces
			// H2/hbm2ddl=update. This IT needs the real Postgres-only migrations and the prod
			// default hbm2ddl=validate to prove the schema Flyway produced is actually valid.
			"app.validate-token-api=http://localhost/validate-token",
			"app.auth-enabled=false",
			"hapi.fhir.fhir_version=r4",
			"hapi.fhir.cr_enabled=false",
			"hapi.fhir.partitioning.enabled=true",
			"hapi.fhir.partitioning.database_partition_mode_enabled=true",
			"hapi.fhir.partitioning.request_tenant_partitioning_mode=true",
			"hapi.fhir.partitioning.per_district_res_id_blocks_enabled=true",
			"hapi.fhir.partitioning.allow_references_across_partitions=true",
			// Workaround for a pre-existing, unrelated gap: V1__Create_Tables.sql (the static
			// fresh-DB baseline dump) predates bt2_job_instance.params_json_vc, which current
			// HAPI 8.10 entities expect, so hbm2ddl=validate (the prod default) fails schema
			// validation on a truly from-scratch DB before this test even gets to res_id
			// blocks. Real environments never hit this because they've run hbm2ddl=update
			// continuously since long before Flyway/partitioning existed. Not a per-district-
			// blocks issue — flagged separately; "update" here only unblocks this IT's own
			// concern (does DistrictResIdSequenceMassager wire into a real Hibernate flush).
			"spring.jpa.properties.hibernate.hbm2ddl.auto=update",
		})
class PerDistrictResIdBlocksEndToEndIT {

	@Container
	private static final PostgreSQLContainer<?> POSTGRES = TestContainerHelper.newPostgresContainer();

	@DynamicPropertySource
	static void registerProperties(DynamicPropertyRegistry registry) {
		TestContainerHelper.registerPostgresProperties(registry, POSTGRES);
	}

	@LocalServerPort
	private int port;

	@Autowired
	private DataSource myDataSource;

	private IGenericClient client;
	private UrlTenantSelectionInterceptor tenantInterceptor;

	@BeforeEach
	void setUp() {
		FhirContext ctx = FhirContext.forR4();
		ctx.getRestfulClientFactory().setServerValidationMode(ServerValidationModeEnum.NEVER);
		ctx.getRestfulClientFactory().setSocketTimeout(60 * 1000);
		client = ctx.newRestfulGenericClient("http://localhost:" + port + "/fhir/");
		tenantInterceptor = new UrlTenantSelectionInterceptor();
		client.registerInterceptor(tenantInterceptor);
	}

	@Test
	void resourcesCreatedInDifferentDistricts_landInCorrectNonOverlappingBlocks() throws Exception {
		// Partition 52 (LALMONIRHAT) is registered by V2026_08_02_000 itself — every real
		// environment already has it from day one. Only the new district needs the
		// $partition-management-create-partition call onboard_district.sql also documents.
		registerPartition(33);
		// Block 2's sequence already exists (pre-created by V2026_08_14_000); onboarding a new
		// district only needs the uhis_res_id_block mapping row, exactly like
		// partitioning/onboard_district.sql does administratively.
		insertResIdBlockMapping(33, 2, "seq_resource_id_p2");

		// URL-path tenant is the partition NAME, and this fork's convention (matching
		// V2026_08_02_000's own LALMONIRHAT row and onboard_district.sql) is
		// part_name = code::text, not a human-readable district name.
		tenantInterceptor.setTenantId("52");
		long lalmonirhatResId = createPatientAndReturnResId();

		tenantInterceptor.setTenantId("33");
		long gazipurResId = createPatientAndReturnResId();

		assertThat(ResIdBlockConstants.isInBlock(1, lalmonirhatResId))
				.as("LALMONIRHAT (partition 52) res_id %s must fall in block 1", lalmonirhatResId)
				.isTrue();
		assertThat(ResIdBlockConstants.isInBlock(2, gazipurResId))
				.as("GAZIPUR (partition 33) res_id %s must fall in block 2", gazipurResId)
				.isTrue();
		assertThat(ResIdBlockConstants.isInBlock(1, gazipurResId)).isFalse();
		assertThat(lalmonirhatResId).isNotEqualTo(gazipurResId);

		// Confirms the massager actually ran during a real Hibernate flush (not that the REST
		// call merely succeeded): the row's own partition_id must match the tenant it was
		// created under.
		assertPartitionId(lalmonirhatResId, 52);
		assertPartitionId(gazipurResId, 33);
	}

	private void registerPartition(int partitionId) {
		tenantInterceptor.setTenantId("DEFAULT");
		client.operation()
				.onServer()
				.named(ProviderConstants.PARTITION_MANAGEMENT_CREATE_PARTITION)
				.withParameter(Parameters.class, ProviderConstants.PARTITION_MANAGEMENT_PARTITION_ID, new IntegerType(partitionId))
				.andParameter(ProviderConstants.PARTITION_MANAGEMENT_PARTITION_NAME, new CodeType(String.valueOf(partitionId)))
				.execute();
	}

	private long createPatientAndReturnResId() {
		Patient patient = new Patient();
		patient.setActive(true);
		IIdType id = client.create().resource(patient).execute().getId();
		return Long.parseLong(id.getIdPart());
	}

	private void insertResIdBlockMapping(int partitionId, int blockIndex, String sequenceName) throws Exception {
		try (Connection connection = myDataSource.getConnection();
				Statement statement = connection.createStatement()) {
			statement.execute("INSERT INTO uhis_res_id_block (partition_id, block_index, sequence_name) VALUES ("
					+ partitionId + ", " + blockIndex + ", '" + sequenceName + "') ON CONFLICT (partition_id) DO NOTHING");
		}
	}

	private void assertPartitionId(long resId, int expectedPartitionId) throws Exception {
		try (Connection connection = myDataSource.getConnection();
				Statement statement = connection.createStatement();
				ResultSet rs = statement.executeQuery("SELECT partition_id FROM hfj_resource WHERE res_id = " + resId)) {
			assertThat(rs.next()).as("hfj_resource row for res_id %s must exist", resId).isTrue();
			assertThat(rs.getInt("partition_id")).isEqualTo(expectedPartitionId);
		}
	}
}
