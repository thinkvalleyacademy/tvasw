package com.tvasw.backend.service;

import io.jsonwebtoken.Claims;
import io.jsonwebtoken.JwtException;
import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.SignatureAlgorithm;
import io.jsonwebtoken.security.Keys;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import java.nio.charset.StandardCharsets;
import java.security.Key;
import java.util.Date;
import java.util.Optional;

@Service
public class JwtService {

    private static final Logger log = LoggerFactory.getLogger(JwtService.class);

    // Console sessions carry this audience; app tokens never do
    private static final String CONSOLE_AUDIENCE = "console";
    private static final long CONSOLE_EXPIRATION_MS = 12 * 60 * 60 * 1000L;

    private final Key key;
    private final long expirationMs;

    public JwtService(@Value("${tvasw.app.jwt-secret:}") String secret,
                      @Value("${tvasw.app.jwt-expiration-ms}") long expirationMs) {
        if (secret.isBlank()) {
            log.warn("No JWT secret configured; logins will not survive a restart");
            this.key = Keys.secretKeyFor(SignatureAlgorithm.HS256);
        } else {
            this.key = Keys.hmacShaKeyFor(secret.getBytes(StandardCharsets.UTF_8));
        }
        this.expirationMs = expirationMs;
    }

    public String createToken(Long userId) {
        Date now = new Date();
        return Jwts.builder()
            .setSubject(userId.toString())
            .setIssuedAt(now)
            .setExpiration(new Date(now.getTime() + expirationMs))
            .signWith(key)
            .compact();
    }

    public Optional<Long> parseUserId(String token) {
        try {
            Claims claims = Jwts.parserBuilder().setSigningKey(key).build().parseClaimsJws(token).getBody();
            if (CONSOLE_AUDIENCE.equals(claims.getAudience())) return Optional.empty();
            return Optional.of(Long.valueOf(claims.getSubject()));
        } catch (JwtException | IllegalArgumentException ex) {
            return Optional.empty();
        }
    }

    public String createConsoleToken(String email) {
        Date now = new Date();
        return Jwts.builder()
            .setSubject(email)
            .setAudience(CONSOLE_AUDIENCE)
            .setIssuedAt(now)
            .setExpiration(new Date(now.getTime() + CONSOLE_EXPIRATION_MS))
            .signWith(key)
            .compact();
    }

    public Optional<String> parseConsoleEmail(String token) {
        try {
            Claims claims = Jwts.parserBuilder().setSigningKey(key).requireAudience(CONSOLE_AUDIENCE)
                .build().parseClaimsJws(token).getBody();
            return Optional.ofNullable(claims.getSubject());
        } catch (JwtException | IllegalArgumentException ex) {
            return Optional.empty();
        }
    }
}
