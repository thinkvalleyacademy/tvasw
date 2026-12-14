package com.tvasw.backend.service;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.web.server.ResponseStatusException;

import java.util.List;

import static org.junit.jupiter.api.Assertions.*;

class TailscaleDevicesTests {

    private final TailscaleDevices devices = new TailscaleDevices("tailscale", new ObjectMapper());

    // Shaped like `tailscale status --json` on H81
    private static final String STATUS = """
        {
          "Self": {"HostName": "prod-box", "DNSName": "prod-box.example.ts.net.", "OS": "linux",
                   "TailscaleIPs": ["100.114.0.1", "fd7a:115c:a1e0::1"], "Tags": ["tag:deployment-server"], "Online": true},
          "Peer": {
            "a": {"HostName": "dev-box", "DNSName": "dev-box.example.ts.net.", "OS": "linux",
                  "TailscaleIPs": ["fd7a:115c:a1e0::2", "100.101.0.2"], "Tags": ["tag:tva-dev-server"], "Online": false},
            "b": {"HostName": "someone's laptop", "OS": "macOS", "TailscaleIPs": ["100.95.0.3"], "Online": true},
            "c": {"HostName": "device-of-shared-to-user", "TailscaleIPs": ["100.67.0.4"], "Tags": ["tag:x"],
                  "ShareeNode": true, "Online": true},
            "d": {"HostName": "", "DNSName": "nameless.example.ts.net.", "OS": "linux",
                  "TailscaleIPs": ["100.70.0.5"], "Tags": ["tag:build-server"], "Online": true}
          }
        }
        """;

    @Test
    void listsOnlyTaggedDevicesOfThisTailnet() {
        List<TailscaleDevices.Device> list = devices.parse(STATUS);
        assertEquals(List.of("dev-box", "nameless", "prod-box"), list.stream().map(TailscaleDevices.Device::name).toList());
        TailscaleDevices.Device dev = list.get(0);
        assertEquals("100.101.0.2", dev.ip()); // IPv4, even when IPv6 comes first
        assertEquals(List.of("tag:tva-dev-server"), dev.tags());
        assertFalse(dev.online());
        assertTrue(list.get(2).online());
    }

    @Test
    void badOutputIsReported() {
        assertEquals(503, assertThrows(ResponseStatusException.class, () -> devices.parse("not json"))
            .getStatusCode().value());
    }

    @Test
    void missingCommandIsReported() {
        TailscaleDevices broken = new TailscaleDevices("/nonexistent/tailscale", new ObjectMapper());
        assertEquals(503, assertThrows(ResponseStatusException.class, broken::list).getStatusCode().value());
    }
}
