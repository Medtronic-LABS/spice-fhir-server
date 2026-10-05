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
 * Applies {@code V2026_09_25_000__Skip_Brac_District_Seed_For_Single_Partition_Mode.sql} against
 * a minimal stand-in for the state {@code V2026_08_02_000}/{@code V2026_08_14_000} leave behind
 * (a seeded district-52 row in both {@code hfj_partition} and {@code uhis_res_id_block}), with
 * the {@code requestTenantPartitioningMode} Flyway placeholder substituted manually the same way
 * Flyway would at migration time.
 */
@Testcontainers
class SkipBracDistrictSeedMigrationIT {

	@Container
	private static final PostgreSQLContainer<?> POSTGRES = TestContainerHelper.newPostgresContainer();

	@Test
	void requestTenantPartitioningModeTrue_leavesBracSeedIntact() throws Exception {
		try (Connection conn = open()) {
			bootstrapSeededState(conn);
			runMigration(conn, /* requestTenantPartitioningMode */ true);

			assertThat(hasRow(conn, "hfj_partition", "part_id", 52)).isTrue();
			assertThat(hasRow(conn, "uhis_res_id_block", "partition_id", 52)).isTrue();
			assertThat(hasRow(conn, "uhis_res_id_block", "partition_id", 0)).isTrue();
		}
	}

	@Test
	void requestTenantPartitioningModeFalse_removesBracSeedOnly() throws Exception {
		try (Connection conn = open()) {
			bootstrapSeededState(conn);
			runMigration(conn, /* requestTenantPartitioningMode */ false);

			assertThat(hasRow(conn, "hfj_partition", "part_id", 52)).isFalse();
			assertThat(hasRow(conn, "uhis_res_id_block", "partition_id", 52)).isFalse();
			// Partition 0's own mapping is untouched either way - it's not BRAC-specific.
			assertThat(hasRow(conn, "uhis_res_id_block", "partition_id", 0)).isTrue();
		}
	}

	private Connection open() throws Exception {
		return DriverManager.getConnection(POSTGRES.getJdbcUrl(), POSTGRES.getUsername(), POSTGRES.getPassword());
	}

	private void bootstrapSeededState(Connection conn) throws Exception {
		try (Statement st = conn.createStatement()) {
			st.execute("DROP TABLE IF EXISTS uhis_res_id_block");
			st.execute("DROP TABLE IF EXISTS hfj_partition");

			st.execute("CREATE TABLE hfj_partition (part_id integer PRIMARY KEY, part_name text, part_desc text)");
			st.execute(
					"INSERT INTO hfj_partition (part_id, part_name, part_desc) "
							+ "VALUES (52, '52', 'District LALMONIRHAT (BBS code 52)')");

			st.execute(
					"CREATE TABLE uhis_res_id_block (partition_id integer PRIMARY KEY, block_index integer NOT NULL, "
							+ "sequence_name text NOT NULL)");
			st.execute(
					"INSERT INTO uhis_res_id_block (partition_id, block_index, sequence_name) "
							+ "VALUES (0, 1, 'seq_resource_id_p1'), (52, 1, 'seq_resource_id_p1')");
		}
	}

	private void runMigration(Connection conn, boolean requestTenantPartitioningMode) throws Exception {
		Path path = Path.of(
				"src/main/resources/db/migration/V2026_09_25_000__Skip_Brac_District_Seed_For_Single_Partition_Mode.sql");
		String sql = Files.readString(path, StandardCharsets.UTF_8)
				.replace("${requestTenantPartitioningMode}", String.valueOf(requestTenantPartitioningMode));
		try (Statement st = conn.createStatement()) {
			st.execute(sql);
		}
	}

	private boolean hasRow(Connection conn, String table, String column, int value) throws Exception {
		try (Statement st = conn.createStatement();
				ResultSet rs = st.executeQuery(
						"SELECT 1 FROM " + table + " WHERE " + column + " = " + value)) {
			return rs.next();
		}
	}
}
