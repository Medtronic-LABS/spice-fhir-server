package ca.uhn.fhir.jpa.starter.resid;

import javax.sql.DataSource;

/**
 * Holds the JDBC {@link DataSource} for {@link DistrictResIdSequenceMassager}.
 *
 * <p>HAPI instantiates the massager via reflection ({@code newInstance}), so it cannot
 * be a Spring bean with constructor injection. The holder is set during Spring context
 * startup before any resource creates run.
 */
public final class ResIdBlockDataSourceHolder {

	private static volatile DataSource dataSource;

	private ResIdBlockDataSourceHolder() {}

	public static void setDataSource(DataSource theDataSource) {
		dataSource = theDataSource;
	}

	public static DataSource getDataSource() {
		return dataSource;
	}

	/** Test-only reset. */
	static void clear() {
		dataSource = null;
	}
}
