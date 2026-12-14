package com.tvasw.backend.controller;

import com.tvasw.backend.dto.ConsoleDtos.*;
import com.tvasw.backend.service.ConsoleService;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;

import java.util.List;

// Console admins (tvasw.console.admin-emails) manage servers and who can see them
@RestController
@RequestMapping("/api/console/admin")
public class ConsoleAdminController {

    private final ConsoleService console;

    public ConsoleAdminController(ConsoleService console) {
        this.console = console;
    }

    @GetMapping("/servers")
    public List<AdminServer> servers() {
        return console.listServers();
    }

    @PostMapping("/servers")
    @ResponseStatus(HttpStatus.CREATED)
    public void createServer(@Valid @RequestBody ServerRequest req) {
        console.createServer(req);
    }

    @PutMapping("/servers/{id}")
    public void updateServer(@PathVariable Long id, @Valid @RequestBody ServerRequest req) {
        console.updateServer(id, req);
    }

    @DeleteMapping("/servers/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void deleteServer(@PathVariable Long id) {
        console.deleteServer(id);
    }

    @PostMapping("/servers/{id}/access")
    @ResponseStatus(HttpStatus.CREATED)
    public void grant(@PathVariable Long id, @Valid @RequestBody AccessRequest req) {
        console.grantAccess(id, req);
    }

    @DeleteMapping("/servers/{id}/access/{accessId}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void revoke(@PathVariable Long id, @PathVariable Long accessId) {
        console.revokeAccess(id, accessId);
    }

    @GetMapping("/tailscale-devices")
    public List<TailscaleDevice> tailscaleDevices() {
        return console.tailscaleDevices();
    }

    @GetMapping("/users")
    public List<AdminUser> users() {
        return console.listUsers();
    }
}
