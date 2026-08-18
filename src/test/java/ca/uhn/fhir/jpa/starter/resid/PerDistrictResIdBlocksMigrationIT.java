package ca.uhn.fhir.jpa.starter.resid;

import ca.uhn.fhir.jpa.starter.common.TestContainerHelper;
import org.junit.jupiter.api.Test;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.Statement;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Applies {@code V2026_08_14_000__Per_District_Res_Id_Blocks.sql} against representative
 * Postgres states (fresh + existing district-1 data / legacy sequence).
 */
@Testcontainers
class PerDistrictResIdBlocksMigrationIT {

	@Container
	private static final PostgreSQLContainer<?> POSTGRES = TestContainerHelper.newPostgresContainer();

	@Test
	void stateA_freshDatabase_createsSequencesAndMapping() throws Exception {
		try (Connection conn = open()) {
			bootstrapMinimalSchema(conn, /* seedResources */ false, /* legacySeqAt */ 1L);
			runMigration(conn);

			assertSequenceBounds(conn, "seq_resource_id_p1", 1L, 99_999_999_999L);
			assertSequenceBounds(conn, "seq_resource_id_p2", 100_000_000_000L, 199_999_999_999L);
			assertMapping(conn, 0, 1, "seq_resource_id_p1");
			assertMapping(conn, 52, 1, "seq_resource_id_p1");

			long next = nextVal(conn, "seq_resource_id_p1");
			assertThat(next).isEqualTo(1L);
			assertThat(ResIdBlockConstants.isInBlock(1, next)).isTrue();

			long d2 = nextVal(conn, "seq_resource_id_p2");
			assertThat(d2).isEqualTo(100_000_000_000L);
			assertThat(ResIdBlockConstants.isInBlock(2, d2)).isTrue();
		}
	}

	@Test
	void stateB_existingDistrict1Data_continuesWithoutRenumbering() throws Exception {
		try (Connection conn = open()) {
			bootstrapMinimalSchema(conn, /* seedResources */ true, /* legacySeqAt */ 1_000_050L);
			runMigration(conn);

			try (Statement st = conn.createStatement();
					ResultSet rs = st.executeQuery("SELECT res_id FROM hfj_resource ORDER BY res_id")) {
				assertThat(rs.next()).isTrue();
				assertThat(rs.getLong(1)).isEqualTo(1L);
				assertThat(rs.next()).isTrue();
				assertThat(rs.getLong(1)).isEqualTo(2L);
				assertThat(rs.next()).isTrue();
				assertThat(rs.getLong(1)).isEqualTo(100L);
				assertThat(rs.next()).isTrue();
				assertThat(rs.getLong(1)).isEqualTo(1_000_000L);
				assertThat(rs.next()).isFalse();
			}

			long next = nextVal(conn, "seq_resource_id_p1");
			// Legacy seq last_value=1000050 with is_called=true → next 1000051; max(res_id)+1=1000001
			assertThat(next).isGreaterThan(1_000_000L);
			assertThat(next).isLessThan(100_000_000_000L);
			assertThat(ResIdBlockConstants.isInBlock(1, next)).isTrue();
		}
	}

	private Connection open() throws Exception {
		return DriverManager.getConnection(POSTGRES.getJdbcUrl(), POSTGRES.getUsername(), POSTGRES.getPassword());
	}

	private void bootstrapMinimalSchema(Connection conn, boolean seedResources, long legacySeqAt) throws Exception {
		try (Statement st = conn.createStatement()) {
			st.execute("DROP TABLE IF EXISTS uhis_res_id_block");
			st.execute("DROP TABLE IF EXISTS hfj_resource");
			st.execute("DROP SEQUENCE IF EXISTS seq_resource_id_p1");
			st.execute("DROP SEQUENCE IF EXISTS seq_resource_id_p2");
			st.execute("DROP SEQUENCE IF EXISTS seq_resource_id");

			st.execute("CREATE SEQUENCE seq_resource_id AS bigint INCREMENT BY 50 START WITH 1");
			st.execute("CREATE TABLE hfj_resource (res_id bigint PRIMARY KEY)");

			if (seedResources) {
				st.execute("INSERT INTO hfj_resource(res_id) VALUES (1), (2), (100), (1000000)");
				st.execute("SELECT setval('seq_resource_id', " + legacySeqAt + ", true)");
			}
		}
	}

	private void runMigration(Connection conn) throws Exception {
		Path path = Path.of("src/main/resources/db/migration/V2026_08_14_000__Per_District_Res_Id_Blocks.sql");
		String sql = Files.readString(path, StandardCharsets.UTF_8);
		try (Statement st = conn.createStatement()) {
			st.execute(sql);
		}
	}

	private void assertSequenceBounds(Connection conn, String name, long min, long max) throws Exception {
		try (Statement st = conn.createStatement();
				ResultSet rs = st.executeQuery(
						"SELECT min_value, max_value FROM pg_sequences WHERE schemaname='public' AND sequencename='"
								+ name
								+ "'")) {
			assertThat(rs.next()).as(name + " exists").isTrue();
			assertThat(rs.getLong("min_value")).isEqualTo(min);
			assertThat(rs.getLong("max_value")).isEqualTo(max);
		}
	}

	private void assertMapping(Connection conn, int partitionId, int blockIndex, String sequenceName)
			throws Exception {
		try (Statement st = conn.createStatement();
				ResultSet rs = st.executeQuery(
						"SELECT block_index, sequence_name FROM uhis_res_id_block WHERE partition_id=" + partitionId)) {
			assertThat(rs.next()).isTrue();
			assertThat(rs.getInt("block_index")).isEqualTo(blockIndex);
			assertThat(rs.getString("sequence_name")).isEqualTo(sequenceName);
		}
	}

	private long nextVal(Connection conn, String sequenceName) throws Exception {
		try (Statement st = conn.createStatement();
				ResultSet rs = st.executeQuery("SELECT nextval('" + sequenceName + "')")) {
			assertThat(rs.next()).isTrue();
			return rs.getLong(1);
		}
	}
}
