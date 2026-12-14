package com.tvasw.backend.model;

import jakarta.persistence.*;
import java.time.Instant;

// A server listed in the console. Clients reach it over Tailscale.
@Entity
@Table(name = "console_servers")
public class ConsoleServer {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false)
    private String name;

    @Column(nullable = false)
    private String tailscaleIp;

    private int panelPort = 5090;

    @Column(length = 500)
    private String description;

    private Instant createdAt = Instant.now();

    protected ConsoleServer() {}

    public ConsoleServer(String name, String tailscaleIp, int panelPort, String description) {
        update(name, tailscaleIp, panelPort, description);
    }

    public void update(String name, String tailscaleIp, int panelPort, String description) {
        this.name = name;
        this.tailscaleIp = tailscaleIp;
        this.panelPort = panelPort;
        this.description = description;
    }

    public Long getId() { return id; }
    public String getName() { return name; }
    public String getTailscaleIp() { return tailscaleIp; }
    public int getPanelPort() { return panelPort; }
    public String getDescription() { return description; }
    public Instant getCreatedAt() { return createdAt; }
}
