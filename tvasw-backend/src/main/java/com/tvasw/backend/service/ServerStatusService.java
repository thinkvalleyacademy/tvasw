package com.tvasw.backend.service;

import com.tvasw.backend.model.ConsoleServer;
import org.springframework.stereotype.Service;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.util.Collection;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

// "Online" means this machine can open the server's panel port over Tailscale.
// Results are cached briefly so page loads don't wait on the network.
@Service
public class ServerStatusService {

    private static final int TIMEOUT_MS = 1500;
    private static final long CACHE_MS = 30_000;

    private record Cached(boolean online, long checkedAt) {}

    private final Map<String, Cached> cache = new ConcurrentHashMap<>();

    public Map<Long, Boolean> online(Collection<ConsoleServer> servers) {
        Map<Long, Boolean> result = new HashMap<>();
        try (ExecutorService pool = Executors.newVirtualThreadPerTaskExecutor()) {
            Map<Long, Future<Boolean>> pending = new HashMap<>();
            for (ConsoleServer s : servers) {
                pending.put(s.getId(), pool.submit(() -> online(s.getTailscaleIp(), s.getPanelPort())));
            }
            pending.forEach((id, f) -> {
                try {
                    result.put(id, f.get());
                } catch (Exception ex) {
                    result.put(id, false);
                }
            });
        }
        return result;
    }

    boolean online(String ip, int port) {
        String key = ip + ":" + port;
        long now = System.currentTimeMillis();
        Cached c = cache.get(key);
        if (c != null && now - c.checkedAt < CACHE_MS) return c.online;
        boolean up;
        try (Socket socket = new Socket()) {
            socket.connect(new InetSocketAddress(ip, port), TIMEOUT_MS);
            up = true;
        } catch (IOException ex) {
            up = false;
        }
        cache.put(key, new Cached(up, now));
        return up;
    }

    public void forget(String ip, int port) {
        cache.remove(ip + ":" + port);
    }
}
