package com.tvasw.backend.model;

import jakarta.persistence.*;
import java.time.Instant;

// Gives a Google account access to a server, as a given Linux user.
// Keyed by email, so access can be given before the person first signs in.
@Entity
@Table(name = "console_server_access",
       uniqueConstraints = @UniqueConstraint(columnNames = {"server_id", "email"}))
public class ServerAccess {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(optional = false, fetch = FetchType.LAZY)
    @JoinColumn(name = "server_id")
    private ConsoleServer server;

    @Column(nullable = false)
    private String email;

    @Column(nullable = false)
    private String linuxUser;

    private Instant createdAt = Instant.now();

    protected ServerAccess() {}

    public ServerAccess(ConsoleServer server, String email, String linuxUser) {
        this.server = server;
        this.email = email;
        this.linuxUser = linuxUser;
    }

    public Long getId() { return id; }
    public ConsoleServer getServer() { return server; }
    public String getEmail() { return email; }
    public String getLinuxUser() { return linuxUser; }
    public Instant getCreatedAt() { return createdAt; }
}
