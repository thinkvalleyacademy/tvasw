package com.tvasw.backend.service;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

// Servers this machine can see on Tailscale, read from `tailscale status --json`
// (no admin rights or API key needed). Only tagged devices are listed: servers
// carry tags in the Tailscale policy, people's phones and laptops don't.
@Service
public class TailscaleDevices {

    public record Device(String name, String ip, String os, List<String> tags, boolean online) {}

    private final String cli;
    private final ObjectMapper json;

    public TailscaleDevices(@Value("${tvasw.console.tailscale-cli:tailscale}") String cli, ObjectMapper json) {
        this.cli = cli;
        this.json = json;
    }

    public List<Device> list() {
        String output;
        Process p = null;
        try {
            p = new ProcessBuilder(cli, "status", "--json").redirectError(ProcessBuilder.Redirect.DISCARD).start();
            p.getOutputStream().close();
            Process proc = p;
            // Read with a time limit, so a stuck command can't hang the request
            byte[] out = CompletableFuture.supplyAsync(() -> {
                try { return proc.getInputStream().readAllBytes(); }
                catch (IOException ex) { throw new UncheckedIOException(ex); }
            }).get(5, TimeUnit.SECONDS);
            if (!p.waitFor(2, TimeUnit.SECONDS) || p.exitValue() != 0) throw unavailable();
            output = new String(out, StandardCharsets.UTF_8);
        } catch (IOException | ExecutionException | TimeoutException ex) {
            throw unavailable();
        } catch (InterruptedException ex) {
            Thread.currentThread().interrupt();
            throw unavailable();
        } finally {
            if (p != null) p.destroyForcibly();
        }
        return parse(output);
    }

    List<Device> parse(String statusJson) {
        JsonNode root;
        try {
            root = json.readTree(statusJson);
        } catch (IOException ex) {
            throw unavailable();
        }
        List<Device> devices = new ArrayList<>();
        add(devices, root.path("Self"));
        root.path("Peer").forEach(peer -> add(devices, peer));
        devices.sort(Comparator.comparing(d -> d.name().toLowerCase()));
        return devices;
    }

    private static void add(List<Device> devices, JsonNode node) {
        if (!node.path("Tags").isArray() || node.path("Tags").isEmpty()) return;
        if (node.path("ShareeNode").asBoolean(false)) return; // shared in from another account
        String ip = null;
        for (JsonNode addr : node.path("TailscaleIPs")) {
            if (addr.asText().matches("\\d+\\.\\d+\\.\\d+\\.\\d+")) { ip = addr.asText(); break; }
        }
        if (ip == null) return;
        List<String> tags = new ArrayList<>();
        node.path("Tags").forEach(t -> tags.add(t.asText()));
        String name = node.path("HostName").asText("");
        if (name.isBlank()) name = node.path("DNSName").asText(ip).split("\\.")[0];
        devices.add(new Device(name, ip, node.path("OS").asText(""), tags, node.path("Online").asBoolean(false)));
    }

    private static ResponseStatusException unavailable() {
        return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,
            "Couldn't read the Tailscale device list on this server. Enter the server by hand.");
    }
}
