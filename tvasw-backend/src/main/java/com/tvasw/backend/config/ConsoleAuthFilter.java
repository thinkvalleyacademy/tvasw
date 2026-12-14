package com.tvasw.backend.config;

import com.tvasw.backend.service.ConsoleService;
import com.tvasw.backend.service.JwtService;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.GrantedAuthority;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;
import java.util.ArrayList;
import java.util.List;

// Console sessions (Google sign-in). Access is checked on every request, so
// removing someone's last server or admin rights takes effect at once.
// Not a @Component: it must only run inside the security chain.
public class ConsoleAuthFilter extends OncePerRequestFilter {

    private final JwtService jwtService;
    private final ConsoleService console;

    public ConsoleAuthFilter(JwtService jwtService, ConsoleService console) {
        this.jwtService = jwtService;
        this.console = console;
    }

    @Override
    protected boolean shouldNotFilter(HttpServletRequest req) {
        return !req.getRequestURI().startsWith("/api/console/");
    }

    @Override
    protected void doFilterInternal(HttpServletRequest req, HttpServletResponse res, FilterChain chain)
            throws ServletException, IOException {
        String header = req.getHeader("Authorization");
        if (header != null && header.startsWith("Bearer ")) {
            jwtService.parseConsoleEmail(header.substring(7)).filter(console::canUseConsole).ifPresent(email -> {
                List<GrantedAuthority> roles = new ArrayList<>(List.of(new SimpleGrantedAuthority("ROLE_CONSOLE")));
                if (console.isAdmin(email)) roles.add(new SimpleGrantedAuthority("ROLE_CONSOLE_ADMIN"));
                SecurityContextHolder.getContext().setAuthentication(
                    new UsernamePasswordAuthenticationToken(email, null, roles));
            });
        }
        chain.doFilter(req, res);
    }
}
