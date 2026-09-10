package ca.uhn.fhir.jpa.starter.util;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.interfaces.ECPrivateKey;
import java.security.interfaces.ECPublicKey;
import java.security.spec.ECGenParameterSpec;
import java.time.Instant;
import java.util.Base64;
import java.util.Date;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;

import com.nimbusds.jose.JWSAlgorithm;
import com.nimbusds.jose.JWSHeader;
import com.nimbusds.jose.crypto.ECDSASigner;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.SignedJWT;

class InternalAssertionVerifierTest {

    private InternalAssertionVerifier internalAssertionVerifier;
    private ECPrivateKey privateKey;
    private ECPrivateKey untrustedPrivateKey;

    @BeforeEach
    void setUp() throws Exception {
        KeyPairGenerator generator = KeyPairGenerator.getInstance("EC");
        generator.initialize(new ECGenParameterSpec("secp256r1"));
        KeyPair keyPair = generator.generateKeyPair();
        privateKey = (ECPrivateKey) keyPair.getPrivate();
        ECPublicKey publicKey = (ECPublicKey) keyPair.getPublic();

        untrustedPrivateKey = (ECPrivateKey) generator.generateKeyPair().getPrivate();

        internalAssertionVerifier = new InternalAssertionVerifier();
        ReflectionTestUtils.setField(internalAssertionVerifier, "publicKeyBase64",
                Base64.getEncoder().encodeToString(publicKey.getEncoded()));
        ReflectionTestUtils.invokeMethod(internalAssertionVerifier, "init");
    }

    private String sign(ECPrivateKey signingKey, Instant issueTime, Instant expirationTime) throws Exception {
        JWTClaimsSet claims = new JWTClaimsSet.Builder()
                .issuer("User")
                .subject("Internal_Assertion")
                .issueTime(Date.from(issueTime))
                .expirationTime(Date.from(expirationTime))
                .build();
        SignedJWT signedJwt = new SignedJWT(new JWSHeader(JWSAlgorithm.ES256), claims);
        signedJwt.sign(new ECDSASigner(signingKey));
        return signedJwt.serialize();
    }

    @Test
    void verifyAcceptsAFreshlySignedAssertion() throws Exception {
        Instant now = Instant.now();
        String assertion = sign(privateKey, now, now.plusSeconds(60));

        assertTrue(internalAssertionVerifier.verify(assertion));
    }

    @Test
    void verifyRejectsExpiredAssertion() throws Exception {
        Instant issuedInThePast = Instant.now().minusSeconds(120);
        String assertion = sign(privateKey, issuedInThePast, issuedInThePast.plusSeconds(60));

        assertFalse(internalAssertionVerifier.verify(assertion));
    }

    @Test
    void verifyRejectsAssertionSignedByAnUntrustedKey() throws Exception {
        Instant now = Instant.now();
        String assertion = sign(untrustedPrivateKey, now, now.plusSeconds(60));

        assertFalse(internalAssertionVerifier.verify(assertion));
    }

    @Test
    void verifyRejectsTamperedSignature() throws Exception {
        Instant now = Instant.now();
        String assertion = sign(privateKey, now, now.plusSeconds(60));
        String tampered = assertion.substring(0, assertion.length() - 4) + "abcd";

        assertFalse(internalAssertionVerifier.verify(tampered));
    }

    @Test
    void verifyRejectsBlankOrMalformedAssertion() {
        assertFalse(internalAssertionVerifier.verify(null));
        assertFalse(internalAssertionVerifier.verify(""));
        assertFalse(internalAssertionVerifier.verify("not-a-jwt"));
    }

    @Test
    void verifyReturnsFalseWhenNoPublicKeyConfigured() throws Exception {
        InternalAssertionVerifier noKeyVerifier = new InternalAssertionVerifier();
        ReflectionTestUtils.invokeMethod(noKeyVerifier, "init");
        Instant now = Instant.now();
        String assertion = sign(privateKey, now, now.plusSeconds(60));

        assertFalse(noKeyVerifier.verify(assertion));
    }
}
