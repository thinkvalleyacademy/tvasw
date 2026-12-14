package com.tvasw.backend.service;

import com.tvasw.backend.dto.ConsoleDtos.*;
import com.tvasw.backend.model.ConsoleServer;
import com.tvasw.backend.model.ConsoleUser;
import com.tvasw.backend.model.ServerAccess;
import com.tvasw.backend.repository.ConsoleServerRepository;
import com.tvasw.backend.repository.ConsoleUserRepository;
import com.tvasw.backend.repository.ServerAccessRepository;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.function.Function;
import java.util.stream.Collectors;

@Service
@Transactional
public class ConsoleService {

    private final ConsoleUserRepository users;
    private final ConsoleServerRepository servers;
    private final ServerAccessRepository access;
    private final ServerStatusService status;
    private final JwtService jwt;
    private final TailscaleDevices tailscale;
    private final Set<String> adminEmails;

    public ConsoleService(ConsoleUserRepository users, ConsoleServerRepository servers, ServerAccessRepository access,
                          ServerStatusService status, JwtService jwt, TailscaleDevices tailscale,
                          @Value("${tvasw.console.admin-emails:}") String adminEmails) {
        this.users = users;
        this.servers = servers;
        this.access = access;
        this.status = status;
        this.jwt = jwt;
        this.tailscale = tailscale;
        this.adminEmails = Arrays.stream(adminEmails.split(","))
            .map(ConsoleService::normalize).filter(e -> !e.isEmpty()).collect(Collectors.toUnmodifiableSet());
    }

    public static String normalize(String email) {
        return email == null ? "" : email.trim().toLowerCase();
    }

    public boolean isAdmin(String email) {
        return adminEmails.contains(normalize(email));
    }

    // Admins, and anyone who has been given at least one server
    @Transactional(readOnly = true)
    public boolean canUseConsole(String email) {
        return isAdmin(email) || access.existsByEmail(normalize(email));
    }

    public LoginResponse login(GoogleTokenVerifier.GoogleUser google) {
        String email = normalize(google.email());
        if (!canUseConsole(email)) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN,
                "This Google account doesn't have console access yet. Please contact Thinkvalley.");
        }
        ConsoleUser user = users.findByEmail(email).orElseGet(() -> users.save(new ConsoleUser(email)));
        user.recordLogin(google.name(), google.picture());
        return new LoginResponse(jwt.createConsoleToken(email), view(user));
    }

    @Transactional(readOnly = true)
    public MeResponse me(String email) {
        ConsoleUser user = users.findByEmail(email).orElseGet(() -> new ConsoleUser(email));
        List<ServerAccess> mine = access.findByEmailOrderByServerNameAsc(email);
        Map<Long, Boolean> online = status.online(mine.stream().map(ServerAccess::getServer).toList());
        List<MyServer> list = mine.stream().map(a -> {
            ConsoleServer s = a.getServer();
            return new MyServer(s.getId(), s.getName(), s.getDescription(), s.getTailscaleIp(), panelUrl(s),
                a.getLinuxUser(), "ssh " + a.getLinuxUser() + "@" + s.getTailscaleIp(),
                online.getOrDefault(s.getId(), false));
        }).toList();
        return new MeResponse(view(user), list);
    }

    // ---- Admin ----

    @Transactional(readOnly = true)
    public List<AdminServer> listServers() {
        List<ConsoleServer> all = servers.findAll().stream()
            .sorted((a, b) -> a.getName().compareToIgnoreCase(b.getName())).toList();
        Map<Long, Boolean> online = status.online(all);
        Map<String, ConsoleUser> byEmail = users.findAll().stream()
            .collect(Collectors.toMap(ConsoleUser::getEmail, Function.identity()));
        return all.stream().map(s -> new AdminServer(s.getId(), s.getName(), s.getDescription(), s.getTailscaleIp(),
            s.getPanelPort(), panelUrl(s), online.getOrDefault(s.getId(), false),
            access.findByServerIdOrderByEmailAsc(s.getId()).stream().map(a -> {
                ConsoleUser u = byEmail.get(a.getEmail());
                return new AccessView(a.getId(), a.getEmail(), a.getLinuxUser(),
                    u != null ? u.getName() : null, u != null ? u.getLastLoginAt() : null);
            }).toList())).toList();
    }

    public void createServer(ServerRequest req) {
        checkTailscaleIp(req.tailscaleIp());
        servers.save(new ConsoleServer(req.name().trim(), req.tailscaleIp(), port(req), trimOrNull(req.description())));
    }

    public void updateServer(Long id, ServerRequest req) {
        checkTailscaleIp(req.tailscaleIp());
        ConsoleServer s = server(id);
        status.forget(s.getTailscaleIp(), s.getPanelPort());
        s.update(req.name().trim(), req.tailscaleIp(), port(req), trimOrNull(req.description()));
    }

    public void deleteServer(Long id) {
        ConsoleServer s = server(id);
        access.deleteByServerId(id);
        servers.delete(s);
    }

    public void grantAccess(Long serverId, AccessRequest req) {
        ConsoleServer s = server(serverId);
        String email = normalize(req.email());
        if (access.existsByServerIdAndEmail(serverId, email)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, email + " already has access to this server");
        }
        access.save(new ServerAccess(s, email, req.linuxUser()));
    }

    public void revokeAccess(Long serverId, Long accessId) {
        access.delete(access.findByIdAndServerId(accessId, serverId)
            .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Access not found")));
    }

    @Transactional(readOnly = true)
    public List<AdminUser> listUsers() {
        return users.findAll().stream()
            .sorted((a, b) -> a.getEmail().compareTo(b.getEmail()))
            .map(u -> new AdminUser(u.getEmail(), u.getName(), isAdmin(u.getEmail()), u.getLastLoginAt(),
                access.countByEmail(u.getEmail())))
            .toList();
    }

    // Tagged Tailscale devices, marked if already in the console
    @Transactional(readOnly = true)
    public List<TailscaleDevice> tailscaleDevices() {
        Set<String> known = servers.findAll().stream().map(ConsoleServer::getTailscaleIp).collect(Collectors.toSet());
        return tailscale.list().stream()
            .map(d -> new TailscaleDevice(d.name(), d.ip(), d.os(), d.tags(), d.online(), known.contains(d.ip())))
            .toList();
    }

    // ---- Helpers ----

    private UserView view(ConsoleUser u) {
        return new UserView(u.getEmail(), u.getName(), u.getPicture(), isAdmin(u.getEmail()));
    }

    private ConsoleServer server(Long id) {
        return servers.findById(id)
            .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Server not found"));
    }

    private static String panelUrl(ConsoleServer s) {
        return "http://" + s.getTailscaleIp() + ":" + s.getPanelPort();
    }

    private static int port(ServerRequest req) {
        return req.panelPort() != null ? req.panelPort() : 5090;
    }

    private static String trimOrNull(String s) {
        return s == null || s.isBlank() ? null : s.trim();
    }

    // Tailscale addresses are 100.64.0.0/10. Anything else is refused, so the
    // status check can't be pointed at other machines.
    static void checkTailscaleIp(String ip) {
        String[] p = ip.split("\\.");
        boolean ok = p.length == 4;
        for (int i = 0; ok && i < 4; i++) {
            int n = Integer.parseInt(p[i]);
            ok = n >= 0 && n <= 255;
        }
        if (!ok || !p[0].equals("100") || Integer.parseInt(p[1]) < 64 || Integer.parseInt(p[1]) > 127) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "tailscaleIp must be a Tailscale address (100.64.x.x to 100.127.x.x)");
        }
    }
}
