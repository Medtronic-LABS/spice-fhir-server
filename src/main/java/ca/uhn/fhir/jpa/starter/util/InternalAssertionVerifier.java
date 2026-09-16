package ca.uhn.fhir.jpa.starter.util;

import java.security.KeyFactory;
import java.security.interfaces.ECPublicKey;
import java.security.spec.X509EncodedKeySpec;
import java.time.Instant;
import java.util.Base64;
import java.util.Date;
import java.util.Objects;

import org.apache.commons.lang3.StringUtils;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.SignedJWT;
import com.nimbusds.jose.crypto.ECDSAVerifier;

import jakarta.annotation.PostConstruct;

/**
 * <p>
 * Standalone verify-only counterpart to common-service's {@code InternalAssertionService} - fhir-
 * server has no common-service dependency, so it carries its own small ES256 verifier for the
 * {@code X-Internal-Assertion} header. Only checks signature and expiry (~300s TTL, ~5s clock-skew
 * allowance); fhir-server has no {@code UserContextDTO} concept, so unlike common-service's
 * verifier there is nothing to reconstruct here - a valid assertion just means
 * {@code AuthenticationInterceptor} can skip its round-trip to auth-service.
 * </p>
 */
@Component
public class InternalAssertionVerifier {

	private static final Logger log = LoggerFactory.getLogger(InternalAssertionVerifier.class);
	private static final long CLOCK_SKEW_SECONDS = 5;

	@Value("${app.internal-assertion-public-key:}")
	private String publicKeyBase64;

	private ECPublicKey publicKey;

	@PostConstruct
	private void init() {
		if (StringUtils.isNotBlank(publicKeyBase64)) {
			try {
				X509EncodedKeySpec keySpec = new X509EncodedKeySpec(Base64.getDecoder().decode(publicKeyBase64));
				KeyFactory keyFactory = KeyFactory.getInstance("EC");
				publicKey = (ECPublicKey) keyFactory.generatePublic(keySpec);
			} catch (Exception exception) {
				log.error("Failed to load internal assertion public key", exception);
			}
		}
	}

	/**
	 * @param assertion the raw {@code X-Internal-Assertion} header value
	 * @return true if the signature is valid and the assertion is within its validity window; false
	 *         if missing, malformed, tampered, expired, or no public key is configured
	 */
	public boolean verify(String assertion) {
		if (Objects.isNull(publicKey) || StringUtils.isBlank(assertion)) {
			return false;
		}
		try {
			SignedJWT signedJwt = SignedJWT.parse(assertion);
			if (!signedJwt.verify(new ECDSAVerifier(publicKey))) {
				return false;
			}
			return isWithinValidityWindow(signedJwt.getJWTClaimsSet());
		} catch (Exception exception) {
			return false;
		}
	}

	private boolean isWithinValidityWindow(JWTClaimsSet claims) {
		Instant now = Instant.now();
		Date expirationTime = claims.getExpirationTime();
		if (Objects.isNull(expirationTime) || now.isAfter(expirationTime.toInstant().plusSeconds(CLOCK_SKEW_SECONDS))) {
			return false;
		}
		Date issueTime = claims.getIssueTime();
		return Objects.isNull(issueTime) || !now.isBefore(issueTime.toInstant().minusSeconds(CLOCK_SKEW_SECONDS));
	}
}
