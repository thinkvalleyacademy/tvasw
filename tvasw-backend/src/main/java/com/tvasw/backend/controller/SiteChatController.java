package com.tvasw.backend.controller;

import com.tvasw.backend.dto.SiteChatRequest;
import com.tvasw.backend.service.RateLimiter;
import com.tvasw.backend.service.SiteChatService;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.web.bind.annotation.*;

import java.net.InetAddress;
import java.net.UnknownHostException;
import java.time.Duration;
import java.util.Map;

// Public website chat, no login needed
@RestController
@RequestMapping("/api/public")
public class SiteChatController {

    private static final String BUSY = "You have sent a lot of messages. Please try again later, or use the contact form.";

    private final SiteChatService chat;
    private final RateLimiter limiter;

    @Value("${tvasw.limits.chat-per-10-minutes}")
    private int perTenMinutes;

    @Value("${tvasw.limits.chat-per-day}")
    private int perDay;

    @Value("${tvasw.limits.chat-global-per-day}")
    private int globalPerDay;

    public SiteChatController(SiteChatService chat, RateLimiter limiter) {
        this.chat = chat;
        this.limiter = limiter;
    }

    @PostMapping("/chat")
    public Map<String, String> chat(@Valid @RequestBody SiteChatRequest req, HttpServletRequest http) {
        String ip = clientIp(http);
        limiter.check("chat-ip:" + ip, perTenMinutes, Duration.ofMinutes(10), BUSY);
        limiter.check("chat-ip-day:" + ip, perDay, Duration.ofDays(1), BUSY);
        limiter.check("chat-global", globalPerDay, Duration.ofDays(1),
            "Our chat assistant is resting for today. Please use the contact form and our team will reply.");
        return Map.of("reply", chat.reply(req.messages()));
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
