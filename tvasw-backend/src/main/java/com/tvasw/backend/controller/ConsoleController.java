package com.tvasw.backend.controller;

import com.tvasw.backend.dto.ConsoleDtos.*;
import com.tvasw.backend.service.ConsoleService;
import com.tvasw.backend.service.GoogleTokenVerifier;
import com.tvasw.backend.service.RateLimiter;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;

import java.net.InetAddress;
import java.net.UnknownHostException;
import java.time.Duration;

@RestController
@RequestMapping("/api/console")
public class ConsoleController {

    private final ConsoleService console;
    private final GoogleTokenVerifier google;
    private final RateLimiter limiter;

    public ConsoleController(ConsoleService console, GoogleTokenVerifier google, RateLimiter limiter) {
        this.console = console;
        this.google = google;
        this.limiter = limiter;
    }

    // Public: the sign-in page needs the Google client ID
    @GetMapping("/auth/config")
    public ConsoleConfig config() {
        return new ConsoleConfig(google.isConfigured() ? google.clientId() : null, google.isConfigured());
    }

    @PostMapping("/auth/google")
    public LoginResponse login(@Valid @RequestBody GoogleLoginRequest req, HttpServletRequest http) {
        limiter.check("console-login:" + clientIp(http), 20, Duration.ofMinutes(15),
            "Too many sign-in attempts. Please try again later.");
        return console.login(google.verify(req.credential()));
    }

    @GetMapping("/me")
    public MeResponse me(Authentication auth) {
        return console.me((String) auth.getPrincipal());
    }

    // Only the local frontend proxy may supply the client address
    private String clientIp(HttpServletRequest http) {
        String forwarded = http.getHeader("X-Forwarded-For");
        try {
            if (forwarded != null && InetAddress.getByName(http.getRemoteAddr()).isLoopbackAddress()) {
                return forwarded;
            }
        } catch (UnknownHostException ignored) {
        }
        return http.getRemoteAddr();
    }
}
