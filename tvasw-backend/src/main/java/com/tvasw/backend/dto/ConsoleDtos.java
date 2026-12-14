package com.tvasw.backend.dto;

import jakarta.validation.constraints.*;

import java.time.Instant;
import java.util.List;

// Request and response bodies of the console API
public final class ConsoleDtos {

    private ConsoleDtos() {}

    public record GoogleLoginRequest(@NotBlank @Size(max = 4096) String credential) {}

    public record ConsoleConfig(String googleClientId, boolean configured) {}

    public record UserView(String email, String name, String picture, boolean admin) {}

    public record LoginResponse(String token, UserView user) {}

    public record MyServer(Long id, String name, String description, String tailscaleIp,
                           String panelUrl, String linuxUser, String sshCommand, boolean online) {}

    public record MeResponse(UserView user, List<MyServer> servers) {}

    public record ServerRequest(
        @NotBlank @Size(max = 100) String name,
        @NotBlank @Pattern(regexp = "^(\\d{1,3}\\.){3}\\d{1,3}$", message = "must be an IPv4 address") String tailscaleIp,
        @Min(1) @Max(65535) Integer panelPort,
        @Size(max = 500) String description) {}

    public record AccessRequest(
        @NotBlank @Email @Size(max = 255) String email,
        @NotBlank @Pattern(regexp = "^[a-z_][a-z0-9_-]{0,31}$", message = "must be a valid Linux username") String linuxUser) {}

    public record AccessView(Long id, String email, String linuxUser, String name, Instant lastLoginAt) {}

    public record AdminServer(Long id, String name, String description, String tailscaleIp, int panelPort,
                              String panelUrl, boolean online, List<AccessView> access) {}

    public record TailscaleDevice(String name, String ip, String os, List<String> tags, boolean online, boolean added) {}

    public record AdminUser(String email, String name, boolean admin, Instant lastLoginAt, long servers) {}
}
