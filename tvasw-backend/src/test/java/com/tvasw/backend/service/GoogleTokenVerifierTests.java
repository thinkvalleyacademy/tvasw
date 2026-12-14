package com.tvasw.backend.service;

import com.nimbusds.jose.JWSAlgorithm;
import com.nimbusds.jose.JWSHeader;
import com.nimbusds.jose.crypto.RSASSASigner;
import com.nimbusds.jose.jwk.RSAKey;
import com.nimbusds.jose.jwk.gen.RSAKeyGenerator;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.SignedJWT;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder;
import org.springframework.web.server.ResponseStatusException;

import java.util.Date;
import java.util.function.Consumer;

import static org.junit.jupiter.api.Assertions.*;

class GoogleTokenVerifierTests {

    static RSAKey googleKey;
    static RSAKey otherKey;
    static GoogleTokenVerifier verifier;

    @BeforeAll
    static void keys() throws Exception {
        googleKey = new RSAKeyGenerator(2048).keyID("g").generate();
        otherKey = new RSAKeyGenerator(2048).keyID("x").generate();
        verifier = new GoogleTokenVerifier("client-1",
            NimbusJwtDecoder.withPublicKey(googleKey.toRSAPublicKey()).build());
    }

    static String token(RSAKey key, Consumer<JWTClaimsSet.Builder> change) throws Exception {
        JWTClaimsSet.Builder claims = new JWTClaimsSet.Builder()
            .issuer("https://accounts.google.com")
            .audience("client-1")
            .subject("123")
            .claim("email", "Client@Example.com")
            .claim("email_verified", true)
            .claim("name", "Client One")
            .issueTime(new Date())
            .expirationTime(new Date(System.currentTimeMillis() + 600_000));
        change.accept(claims);
        SignedJWT jwt = new SignedJWT(new JWSHeader.Builder(JWSAlgorithm.RS256).keyID(key.getKeyID()).build(), claims.build());
        jwt.sign(new RSASSASigner(key));
        return jwt.serialize();
    }

    static int status(String credential) {
        return assertThrows(ResponseStatusException.class, () -> verifier.verify(credential)).getStatusCode().value();
    }

    @Test
    void acceptsValidToken() throws Exception {
        GoogleTokenVerifier.GoogleUser user = verifier.verify(token(googleKey, c -> {}));
        assertEquals("client@example.com", user.email());
        assertEquals("Client One", user.name());
    }

    @Test
    void acceptsShortIssuer() throws Exception {
        assertNotNull(verifier.verify(token(googleKey, c -> c.issuer("accounts.google.com"))));
    }

    @Test
    void rejectsBadTokens() throws Exception {
        assertEquals(401, status(token(otherKey, c -> {})));
        assertEquals(401, status(token(googleKey, c -> c.audience("someone-else"))));
        assertEquals(401, status(token(googleKey, c -> c.issuer("https://evil.example"))));
        assertEquals(401, status(token(googleKey, c -> c.expirationTime(new Date(System.currentTimeMillis() - 600_000)))));
        assertEquals(401, status(token(googleKey, c -> c.claim("email_verified", false))));
        assertEquals(401, status("not-a-token"));
    }

    @Test
    void notConfigured() {
        GoogleTokenVerifier off = new GoogleTokenVerifier("");
        assertFalse(off.isConfigured());
        assertEquals(503, assertThrows(ResponseStatusException.class, () -> off.verify("x")).getStatusCode().value());
    }
}
