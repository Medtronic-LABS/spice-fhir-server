package ca.uhn.fhir.jpa.starter.util;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.test.util.ReflectionTestUtils;

class AuthenticationInterceptorTest {

    private InternalAssertionVerifier internalAssertionVerifier;
    private AuthenticationInterceptor authenticationInterceptor;

    @BeforeEach
    void setUp() {
        internalAssertionVerifier = mock(InternalAssertionVerifier.class);
        authenticationInterceptor = new AuthenticationInterceptor(internalAssertionVerifier);
        ReflectionTestUtils.setField(authenticationInterceptor, "authEnabled", true);
        // An unreachable target: if the legacy validate-token REST call were attempted despite a
        // valid internal assertion, it would fail against this non-existent host, and the request
        // would be rejected instead of the fast path returning true.
        ReflectionTestUtils.setField(authenticationInterceptor, "targetUrl", "http://auth-service.invalid/authenticate");
    }

    @Test
    void skipsAuthServiceRoundTrip_whenInternalAssertionIsValid() {
        when(internalAssertionVerifier.verify("valid-assertion")).thenReturn(true);

        MockHttpServletRequest request = new MockHttpServletRequest("GET", "/fhir/Patient");
        request.addHeader(FHIRResources.HEADER_INTERNAL_ASSERTION, "valid-assertion");
        MockHttpServletResponse response = new MockHttpServletResponse();

        boolean result = authenticationInterceptor.incomingRequestPreProcessed(request, response);

        assertTrue(result);
    }

    @Test
    void fallsBackToLegacyValidation_whenInternalAssertionHeaderAbsent() {
        MockHttpServletRequest request = new MockHttpServletRequest("GET", "/fhir/Patient");
        MockHttpServletResponse response = new MockHttpServletResponse();

        boolean result = authenticationInterceptor.incomingRequestPreProcessed(request, response);

        // No Authorization/client header either, so the legacy path rejects the request - proving
        // the absence of the assertion header does not grant access on its own.
        assertFalse(result);
        verify(internalAssertionVerifier, never()).verify(org.mockito.ArgumentMatchers.anyString());
    }

    @Test
    void fallsBackToLegacyValidation_whenInternalAssertionIsInvalid() {
        when(internalAssertionVerifier.verify("tampered")).thenReturn(false);

        MockHttpServletRequest request = new MockHttpServletRequest("GET", "/fhir/Patient");
        request.addHeader(FHIRResources.HEADER_INTERNAL_ASSERTION, "tampered");
        MockHttpServletResponse response = new MockHttpServletResponse();

        boolean result = authenticationInterceptor.incomingRequestPreProcessed(request, response);

        // Falls through to the legacy path, which also fails (no Authorization/client header) -
        // an invalid assertion must never grant access.
        assertFalse(result);
    }
}
