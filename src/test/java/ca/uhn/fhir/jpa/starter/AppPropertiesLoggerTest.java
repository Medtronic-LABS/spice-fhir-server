package ca.uhn.fhir.jpa.starter;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.IOException;

import org.apache.commons.lang3.StringUtils;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.springframework.boot.context.properties.bind.Binder;
import org.springframework.boot.env.YamlPropertySourceLoader;
import org.springframework.core.env.StandardEnvironment;
import org.springframework.core.io.ClassPathResource;

/**
 * UHIS-3150: the access-log format lives in application.yaml, not in the
 * upstream AppProperties default. Binds the real file the way Spring Boot does,
 * so a placeholder such as {@code ${servletPath}} must survive binding as text.
 */
class AppPropertiesLoggerTest {

    private static Binder binder;

    @BeforeAll
    static void loadApplicationYaml() throws IOException {
        StandardEnvironment environment = new StandardEnvironment();
        new YamlPropertySourceLoader()
            .load("application.yaml", new ClassPathResource("application.yaml"))
            .forEach(environment.getPropertySources()::addLast);
        binder = Binder.get(environment);
    }

    private static AppProperties.Logger boundLogger() {
        return binder.bind("hapi.fhir.logger", AppProperties.Logger.class).get();
    }

    @Test
    void accessFormatOmitsSearchParametersAndDuplicateFields() {
        String format = boundLogger().getFormat();

        assertFalse(format.contains("requestParameters"));
        assertFalse(format.contains("Params["));
        assertEquals(1, StringUtils.countMatches(format, "Operation["));
        assertEquals(1, StringUtils.countMatches(format, "UA["));
        assertEquals(1, StringUtils.countMatches(format, "ResponseEncoding["));
        assertTrue(format.contains("Path[${servletPath}]"));
        assertTrue(format.contains("Source[${requestHeader.x-forwarded-for}]"));
    }

    @Test
    void errorFormatStillRecordsVerbAndUrl() {
        assertEquals("ERROR - ${requestVerb} ${requestUrl}", boundLogger().getError_format());
    }

    @Test
    void loggerNameAndExceptionLoggingUnchanged() {
        AppProperties.Logger logger = boundLogger();
        assertEquals("fhirtest.access", logger.getName());
        assertTrue(logger.getLog_exceptions());
    }

    @Test
    void cqlEngineDebugLoggerIsInfo() {
        assertEquals("INFO", binder.bind("logging.level.org.opencds.cqf.cql.engine.debug", String.class).get());
    }
}
