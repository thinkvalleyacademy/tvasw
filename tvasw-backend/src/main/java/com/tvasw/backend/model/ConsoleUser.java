package com.tvasw.backend.model;

import jakarta.persistence.*;
import java.time.Instant;

// Someone who has signed in to the console with Google
@Entity
@Table(name = "console_users")
public class ConsoleUser {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false, unique = true)
    private String email;

    @Column(nullable = false)
    private String name;

    @Column(length = 1000)
    private String picture;

    private Instant createdAt = Instant.now();

    private Instant lastLoginAt;

    protected ConsoleUser() {}

    public ConsoleUser(String email) {
        this.email = email;
        this.name = email;
    }

    public void recordLogin(String name, String picture) {
        this.name = name;
        this.picture = picture;
        this.lastLoginAt = Instant.now();
    }

    public Long getId() { return id; }
    public String getEmail() { return email; }
    public String getName() { return name; }
    public String getPicture() { return picture; }
    public Instant getCreatedAt() { return createdAt; }
    public Instant getLastLoginAt() { return lastLoginAt; }
}
