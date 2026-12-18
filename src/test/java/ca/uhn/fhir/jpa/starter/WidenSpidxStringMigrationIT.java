package ca.uhn.fhir.jpa.starter;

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
 * Applies {@code V2026_12_12_000__Widen_Hfj_Spidx_String_Values.sql} (UHIS-3944) against a
 * minimal {@code hfj_spidx_string} in the two states real databases are in: 200 wide (built from
 * the V1 dump) and 768 wide (upgraded in place by HAPI's own migrator).
 */
@Testcontainers
class WidenSpidxStringMigrationIT {

	private static final Path MIGRATION =
			Path.of("src/main/resources/db/migration/V2026_12_12_000__Widen_Hfj_Spidx_String_Values.sql");

	@Container
	private static final PostgreSQLContainer<?> POSTGRES = TestContainerHelper.newPostgresContainer();

	@Test
	void v1Schema_isWidenedAndAcceptsLongValues() throws Exception {
		try (Connection conn = open()) {
			createTable(conn, 200);
			runMigration(conn);

			assertThat(width(conn, "sp_value_exact")).isEqualTo(768);
			assertThat(width(conn, "sp_value_normalized")).isEqualTo(768);
			// the value that failed on a V1-built database: a 700+ character JSON string
			insertValue(conn, "{\"URGENT\":[\"" + "x".repeat(700) + "\"]}");
		}
	}

	@Test
	void alreadyWideSchema_isLeftUnchangedAndRerunSafe() throws Exception {
		try (Connection conn = open()) {
			createTable(conn, 768);
			runMigration(conn);
			runMigration(conn);

			assertThat(width(conn, "sp_value_exact")).isEqualTo(768);
			assertThat(width(conn, "sp_value_normalized")).isEqualTo(768);
		}
	}

	@Test
	void valueBeyondHapiMaxLength_isStillRejected() throws Exception {
		try (Connection conn = open()) {
			createTable(conn, 200);
			runMigration(conn);

			// HAPI truncates to 768 before writing, so a longer value never reaches the column
			org.junit.jupiter.api.Assertions.assertThrows(
					java.sql.SQLException.class, () -> insertValue(conn, "y".repeat(769)));
		}
	}

	private Connection open() throws Exception {
		return DriverManager.getConnection(POSTGRES.getJdbcUrl(), POSTGRES.getUsername(), POSTGRES.getPassword());
	}

	private void createTable(Connection conn, int width) throws Exception {
		try (Statement st = conn.createStatement()) {
			st.execute("DROP TABLE IF EXISTS hfj_spidx_string");
			st.execute("CREATE TABLE hfj_spidx_string (sp_id bigint PRIMARY KEY, sp_value_exact varchar(" + width
					+ "), sp_value_normalized varchar(" + width + "))");
		}
	}

	private void runMigration(Connection conn) throws Exception {
		try (Statement st = conn.createStatement()) {
			st.execute(Files.readString(MIGRATION, StandardCharsets.UTF_8));
		}
	}

	private void insertValue(Connection conn, String value) throws Exception {
		try (Statement st = conn.createStatement()) {
			st.execute("INSERT INTO hfj_spidx_string VALUES (" + System.nanoTime() + ", '" + value + "', '" + value + "')");
		}
	}

	private int width(Connection conn, String column) throws Exception {
		try (Statement st = conn.createStatement();
				ResultSet rs = st.executeQuery("SELECT character_maximum_length FROM information_schema.columns "
						+ "WHERE table_name = 'hfj_spidx_string' AND column_name = '" + column + "'")) {
			rs.next();
			return rs.getInt(1);
		}
	}
}
