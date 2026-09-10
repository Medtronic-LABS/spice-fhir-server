package ca.uhn.fhir.jpa.starter.util;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;

class FHIRResourcesTest {

    @Test
    void headerInternalAssertion_hasExpectedHeaderName() {
        assertEquals("X-Internal-Assertion", FHIRResources.HEADER_INTERNAL_ASSERTION);
    }
}
