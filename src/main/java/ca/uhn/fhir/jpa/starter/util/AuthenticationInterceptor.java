package ca.uhn.fhir.jpa.starter.util;

import ca.uhn.fhir.interceptor.api.Interceptor;
import ca.uhn.fhir.rest.server.interceptor.InterceptorAdapter;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.apache.commons.lang3.StringUtils;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.stereotype.Component;
import org.springframework.web.client.HttpClientErrorException;
import org.springframework.web.client.HttpStatusCodeException;
import org.springframework.web.client.RestTemplate;

import java.io.IOException;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

@Component
@Interceptor
public class AuthenticationInterceptor extends InterceptorAdapter {

	private static final Logger log = LoggerFactory.getLogger(AuthenticationInterceptor.class);

	private static final Pattern BASE_ENDPOINT_PATTERN = Pattern.compile(FHIRResources.FHIR_URI_REGEX);

	private static final String REJECTION_UNAUTHORIZED = "unauthorized";

	private static final String REJECTION_UPSTREAM = "upstream_http_error";

	private static final String REJECTION_FAILURE = "authentication_failure";

	@Value("${app.validate-token-api}")
	private String targetUrl;

	@Value("${app.auth-enabled:true}")
	private boolean authEnabled;

	private final InternalAssertionVerifier internalAssertionVerifier;

	private RestTemplate restTemplate = new RestTemplate();

	public AuthenticationInterceptor(InternalAssertionVerifier internalAssertionVerifier) {
		this.internalAssertionVerifier = internalAssertionVerifier;
	}

	@jakarta.annotation.PostConstruct
	public void logAuthConfig() {
		log.info("AuthenticationInterceptor initialized: auth-enabled={}", authEnabled);
	}

	/**
	 * Overrides the incomingRequestPreProcessed method to handle authentication
	 * logic.
	 * <p>
	 * Does not write an INFO line for the request URI. When this method rejects
	 * the request and returns {@code false}, it writes one WARN containing the
	 * HTTP method, the path from {@link HttpServletRequest#getRequestURI()}
	 * with any query string removed, the response status, and a fixed reason.
	 * Tokens, query parameters, request bodies, and exception messages are not
	 * logged (UHIS-3150).
	 * </p>
	 *
	 * @param request  The incoming HttpServletRequest.
	 * @param response The HttpServletResponse to be modified if needed.
	 * @return True if the request has been pre-processed; false otherwise.
	 */
	@Override
	public boolean incomingRequestPreProcessed(HttpServletRequest request, HttpServletResponse response) {
		if (!authEnabled) {
			return super.incomingRequestPreProcessed(request, response);
		}
		String uri = request.getRequestURI();
		String token = request.getHeader(HttpHeaders.AUTHORIZATION);
		String client = request.getHeader(FHIRResources.CLIENT);
		if (request.getRequestURI().contains(FHIRResources.SWAGGER)) {
			return super.incomingRequestPreProcessed(request, response);
		}
		// No isFhirRequest(uri) gate here (unlike the legacy bearer-token branch below): this
		// interceptor is registered only on the HAPI RestfulServer bound to /fhir/* (see
		// StarterJpaConfig#registerCustomInterceptors and Application#hapiServletRegistration), so
		// incomingRequestPreProcessed never sees a non-FHIR URI in the first place - a valid assertion
		// authenticating "any URI reaching this interceptor" is already FHIR-scoped in practice.
		String internalAssertion = request.getHeader(FHIRResources.HEADER_INTERNAL_ASSERTION);
		if (StringUtils.isNoneBlank(internalAssertion) && internalAssertionVerifier.verify(internalAssertion)) {
			return super.incomingRequestPreProcessed(request, response);
		}
		String rejectionReason;
		try {
			if (StringUtils.isNoneBlank(token)
					&& StringUtils.isNoneBlank(client)
					&& token.startsWith(FHIRResources.BEARER)
					&& isFhirRequest(uri)) {
				makeRestCallWithAuthorization(token, client);
				return super.incomingRequestPreProcessed(request, response);
			} else {
				rejectionReason = REJECTION_UNAUTHORIZED;
				errorResponseWriter(
						response, FHIRResources.UNAUTHORIZED_ERROR_MESSAGE, FHIRResources.UNAUTHORIZED_CODE);
			}
		} catch (HttpClientErrorException.Unauthorized exception) {
			rejectionReason = REJECTION_UNAUTHORIZED;
			errorResponseWriter(response, FHIRResources.UNAUTHORIZED_ERROR_MESSAGE, FHIRResources.UNAUTHORIZED_CODE);
		} catch (HttpStatusCodeException exception) {
			rejectionReason = REJECTION_UPSTREAM;
			errorResponseWriter(
					response, exception.getMessage(), exception.getStatusCode().value());
		} catch (Exception exception) {
			rejectionReason = REJECTION_FAILURE;
			errorResponseWriter(response, exception.getMessage(), FHIRResources.OTHER_EXCEPTION_CODE);
		}
		logRejectedRequest(request, response, rejectionReason);
		return false;
	}

	/**
	 * One WARN for a rejected request. The path has no query string, and the
	 * reason is a fixed category rather than an exception message.
	 */
	private void logRejectedRequest(HttpServletRequest request, HttpServletResponse response, String reason) {
		log.warn(
				"FHIR request rejected: method={} path={} status={} reason={}",
				request.getMethod(),
				pathWithoutQuery(request),
				response.getStatus(),
				reason);
	}

	private static String pathWithoutQuery(HttpServletRequest request) {
		String uri = request.getRequestURI();
		if (uri == null) {
			return "";
		}
		int query = uri.indexOf('?');
		return query < 0 ? uri : uri.substring(0, query);
	}

	/**
	 * Checks whether the URI addresses this FHIR endpoint, in either the unpartitioned shape
	 * ({@code /fhir/}, {@code /fhir/Patient}) or its partition-mode equivalent. Under partition
	 * mode HAPI's URL-base tenant strategy puts a tenant segment ahead of everything else, so the
	 * same two calls arrive as {@code /fhir/DEFAULT} (transaction bundle) and
	 * {@code /fhir/52/Patient} (read), and the resource name is no longer the first segment.
	 *
	 * @param uri The URI to be checked.
	 * @return True if the URI addresses the FHIR endpoint; false otherwise.
	 */
	private boolean isFhirRequest(String uri) {
		if (isBaseEndpoint(uri) || isFhirResourceRequest(uri)) {
			return true;
		}
		String withoutTenant = stripTenantSegment(uri);
		return !withoutTenant.equals(uri) && (isBaseEndpoint(withoutTenant) || isFhirResourceRequest(withoutTenant));
	}

	private boolean isBaseEndpoint(String uri) {
		Matcher matcher = BASE_ENDPOINT_PATTERN.matcher(uri);
		return matcher.matches();
	}

	/**
	 * Drops the segment directly after {@code /fhir/} so a partitioned URI can be checked against
	 * the same rules as an unpartitioned one: {@code /fhir/52/Patient} becomes
	 * {@code /fhir/Patient}, and a bare {@code /fhir/DEFAULT} becomes {@code /fhir/}. Returns the
	 * URI unchanged when there is no such segment, which is how callers detect a no-op.
	 */
	private String stripTenantSegment(String uri) {
		String base = FHIRResources.BACK_SLASH + FHIRResources.FHIR + FHIRResources.BACK_SLASH;
		int baseIndex = uri.indexOf(base);
		if (baseIndex < 0) {
			return uri;
		}
		int tenantStart = baseIndex + base.length();
		if (tenantStart >= uri.length()) {
			return uri;
		}
		int tenantEnd = uri.indexOf(FHIRResources.BACK_SLASH, tenantStart);
		return tenantEnd < 0
				? uri.substring(0, tenantStart)
				: uri.substring(0, tenantStart) + uri.substring(tenantEnd + 1);
	}

	/**
	 * Checks if the given URI corresponds to a FHIR resource request.
	 *
	 * @param uri The URI to be checked.
	 * @return True if the URI represents a FHIR resource request; false otherwise.
	 */
	private boolean isFhirResourceRequest(String uri) {
		List<String> resources = FHIRResources.ALL_RESOURCES;
		return resources.stream()
						.anyMatch(resource -> uri.contains(
								FHIRResources.BACK_SLASH + FHIRResources.FHIR + FHIRResources.BACK_SLASH + resource))
				|| uri.contains("reindex");
	}

	/**
	 * Write Error Messages in Response
	 *
	 * @param message Error Message
	 * @param code    status code
	 * @throws IOException If an I/O error occurs.
	 */
	private void errorResponseWriter(HttpServletResponse response, String message, int code) {
		try {
			response.setStatus(code);
			response.getWriter().write(String.format(FHIRResources.UNAUTHORIZED_MESSAGE, message, code));
			response.setContentType(FHIRResources.APPLICATION_JSON);
		} catch (IOException e) {
			log.error("Exception during Response Write", e);
			throw new UnsupportedOperationException(e);
		}
	}

	/**
	 * Makes a REST call with the provided access key ID and secret access key for
	 * authorization.
	 *
	 * @param token access token.
	 * @throws IOException If an I/O error occurs.
	 */
	private ResponseEntity<String> makeRestCallWithAuthorization(String token, String client) {
		HttpHeaders headers = new HttpHeaders();
		headers.setContentType(MediaType.APPLICATION_JSON);
		headers.set(FHIRResources.AUTHORIZATION, token);
		headers.set(FHIRResources.CLIENT, client);
		HttpEntity<String> requestEntity = new HttpEntity<>(headers);
		ResponseEntity<String> authResponse = restTemplate.postForEntity(targetUrl, requestEntity, String.class);
		return authResponse;
	}
}
