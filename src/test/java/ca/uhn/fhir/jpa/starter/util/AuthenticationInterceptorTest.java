package ca.uhn.fhir.jpa.starter.util;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.nio.charset.StandardCharsets;
import java.util.List;

import ch.qos.logback.classic.Level;
import ch.qos.logback.classic.Logger;
import ch.qos.logback.classic.spi.ILoggingEvent;
import ch.qos.logback.core.read.ListAppender;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.web.client.HttpClientErrorException;
import org.springframework.web.client.HttpServerErrorException;
import org.springframework.web.client.RestTemplate;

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

    @Test
    void doesNotLogIncomingRequestUri() {
        Logger logger = (Logger) LoggerFactory.getLogger(AuthenticationInterceptor.class);
        ListAppender<ILoggingEvent> appender = new ListAppender<>();
        appender.start();
        logger.addAppender(appender);
        try {
            MockHttpServletRequest request = new MockHttpServletRequest("GET", "/fhir/RelatedPerson");
            request.setQueryString("identifier=http://mdtlabs.com/village-id|1057");
            MockHttpServletResponse response = new MockHttpServletResponse();

            boolean result = authenticationInterceptor.incomingRequestPreProcessed(request, response);

            assertFalse(result);
            List<String> messages = appender.list.stream().map(ILoggingEvent::getFormattedMessage).toList();
            assertTrue(messages.stream().noneMatch(message -> message.contains("Incoming request URI")));
            assertTrue(messages.stream().noneMatch(message -> message.contains("village-id")));
        } finally {
            logger.detachAppender(appender);
        }
    }

    @Test
    void missingAuthorization_logsOneUnauthorizedWarnWithoutSecrets() {
        MockHttpServletRequest request = new MockHttpServletRequest("GET", "/fhir/metadata");
        request.setRequestURI("/fhir/metadata?token=in-path");
        request.setQueryString("identifier=village-id&access_token=query-secret");
        request.addHeader(HttpHeaders.AUTHORIZATION, "Bearer super-secret-token-value");
        request.addHeader(FHIRResources.HEADER_INTERNAL_ASSERTION, "assertion-secret");
        MockHttpServletResponse response = new MockHttpServletResponse();

        List<ILoggingEvent> events = eventsDuring(() -> {
            boolean result = authenticationInterceptor.incomingRequestPreProcessed(request, response);
            assertFalse(result);
        });

        assertEquals(401, response.getStatus());
        List<String> warnings = rejectionWarnings(events);
        assertEquals(1, warnings.size());
        assertEquals(
            "FHIR request rejected: method=GET path=/fhir/metadata status=401 reason=unauthorized",
            warnings.get(0));
        String logged = events.stream().map(ILoggingEvent::getFormattedMessage).reduce("", (left, right) -> left + "\n" + right);
        assertFalse(logged.contains("super-secret-token-value"));
        assertFalse(logged.contains("Bearer"));
        assertFalse(logged.contains("assertion-secret"));
        assertFalse(logged.contains("village-id"));
        assertFalse(logged.contains("query-secret"));
        assertFalse(logged.contains("in-path"));
        assertFalse(logged.contains("access_token"));
        assertFalse(logged.contains("?"));
    }

    @Test
    void noAuthorizationHeader_logsOneUnauthorizedWarnWithoutQuery() {
        MockHttpServletRequest request = new MockHttpServletRequest("GET", "/fhir/metadata");
        request.setQueryString("identifier=TEST123");
        request.addHeader(FHIRResources.CLIENT, "mob");
        MockHttpServletResponse response = new MockHttpServletResponse();

        List<ILoggingEvent> events = eventsDuring(() -> {
            boolean result = authenticationInterceptor.incomingRequestPreProcessed(request, response);
            assertFalse(result);
        });

        assertEquals(401, response.getStatus());
        List<ILoggingEvent> warnings = events.stream().filter(event -> event.getLevel() == Level.WARN).toList();
        assertEquals(1, warnings.size());
        assertEquals(
            "FHIR request rejected: method=GET path=/fhir/metadata status=401 reason=unauthorized",
            warnings.get(0).getFormattedMessage());
        String logged = events.stream().map(ILoggingEvent::getFormattedMessage).reduce("", (left, right) -> left + "\n" + right);
        assertFalse(logged.contains("Authorization"));
        assertFalse(logged.contains("Bearer"));
        assertFalse(logged.contains("TEST123"));
        assertFalse(logged.contains("identifier"));
        assertFalse(logged.contains("?"));
        assertTrue(events.stream().noneMatch(event ->
            event.getLevel() == Level.INFO && event.getFormattedMessage().contains("Incoming request URI")));
    }

    @Test
    void successfulAuthentication_doesNotLogRejection() {
        when(internalAssertionVerifier.verify("valid-assertion")).thenReturn(true);
        MockHttpServletRequest request = new MockHttpServletRequest("GET", "/fhir/Patient");
        request.addHeader(FHIRResources.HEADER_INTERNAL_ASSERTION, "valid-assertion");
        MockHttpServletResponse response = new MockHttpServletResponse();

        List<ILoggingEvent> events = eventsDuring(
            () -> assertTrue(authenticationInterceptor.incomingRequestPreProcessed(request, response)));

        assertTrue(rejectionWarnings(events).isEmpty());
    }

    @Test
    void upstreamHttpError_logsActualStatusWithoutExceptionMessage() {
        RestTemplate restTemplate = mock(RestTemplate.class);
        when(restTemplate.postForEntity(anyString(), any(), eq(String.class)))
            .thenThrow(HttpServerErrorException.create(
                HttpStatus.BAD_GATEWAY,
                "Bearer secret-from-upstream",
                HttpHeaders.EMPTY,
                new byte[0],
                StandardCharsets.UTF_8));
        ReflectionTestUtils.setField(authenticationInterceptor, "restTemplate", restTemplate);

        MockHttpServletRequest request = authenticatedFhirRequest();
        MockHttpServletResponse response = new MockHttpServletResponse();

        List<ILoggingEvent> events = eventsDuring(
            () -> assertFalse(authenticationInterceptor.incomingRequestPreProcessed(request, response)));

        assertEquals(502, response.getStatus());
        List<String> warnings = rejectionWarnings(events);
        assertEquals(1, warnings.size());
        assertEquals(
            "FHIR request rejected: method=GET path=/fhir/Patient status=502 reason=upstream_http_error",
            warnings.get(0));
        assertFalse(warnings.get(0).contains("secret-from-upstream"));
    }

    @Test
    void unexpectedFailure_logsFixedReasonWithoutExceptionMessage() {
        RestTemplate restTemplate = mock(RestTemplate.class);
        when(restTemplate.postForEntity(anyString(), any(), eq(String.class)))
            .thenThrow(new IllegalStateException("Bearer leaked-token village-id"));
        ReflectionTestUtils.setField(authenticationInterceptor, "restTemplate", restTemplate);

        MockHttpServletRequest request = authenticatedFhirRequest();
        MockHttpServletResponse response = new MockHttpServletResponse();

        List<ILoggingEvent> events = eventsDuring(
            () -> assertFalse(authenticationInterceptor.incomingRequestPreProcessed(request, response)));

        assertEquals(500, response.getStatus());
        List<String> warnings = rejectionWarnings(events);
        assertEquals(1, warnings.size());
        assertEquals(
            "FHIR request rejected: method=GET path=/fhir/Patient status=500 reason=authentication_failure",
            warnings.get(0));
        assertFalse(warnings.get(0).contains("leaked-token"));
        assertFalse(warnings.get(0).contains("village-id"));
    }

    @Test
    void upstreamUnauthorized_logsOneUnauthorizedWarn() {
        RestTemplate restTemplate = mock(RestTemplate.class);
        when(restTemplate.postForEntity(anyString(), any(), eq(String.class)))
            .thenThrow(HttpClientErrorException.create(
                HttpStatus.UNAUTHORIZED,
                "Bearer secret-from-auth",
                HttpHeaders.EMPTY,
                new byte[0],
                StandardCharsets.UTF_8));
        ReflectionTestUtils.setField(authenticationInterceptor, "restTemplate", restTemplate);

        MockHttpServletRequest request = authenticatedFhirRequest();
        MockHttpServletResponse response = new MockHttpServletResponse();

        List<ILoggingEvent> events = eventsDuring(
            () -> assertFalse(authenticationInterceptor.incomingRequestPreProcessed(request, response)));

        assertEquals(401, response.getStatus());
        assertEquals(List.of(
            "FHIR request rejected: method=GET path=/fhir/Patient status=401 reason=unauthorized"),
            rejectionWarnings(events));
        assertFalse(rejectionWarnings(events).get(0).contains("secret-from-auth"));
    }

    private MockHttpServletRequest authenticatedFhirRequest() {
        MockHttpServletRequest request = new MockHttpServletRequest("GET", "/fhir/Patient");
        request.addHeader(HttpHeaders.AUTHORIZATION, "Bearer request-token");
        request.addHeader(FHIRResources.CLIENT, "mob");
        return request;
    }

    private List<ILoggingEvent> eventsDuring(Runnable action) {
        Logger logger = (Logger) LoggerFactory.getLogger(AuthenticationInterceptor.class);
        ListAppender<ILoggingEvent> appender = new ListAppender<>();
        appender.start();
        logger.addAppender(appender);
        try {
            action.run();
            return List.copyOf(appender.list);
        } finally {
            logger.detachAppender(appender);
        }
    }

    private static List<String> rejectionWarnings(List<ILoggingEvent> events) {
        return events.stream()
            .filter(event -> event.getLevel() == Level.WARN)
            .map(ILoggingEvent::getFormattedMessage)
            .filter(message -> message.startsWith("FHIR request rejected:"))
            .toList();
    }
}
