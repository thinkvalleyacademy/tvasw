package com.tvasw.backend;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.tvasw.backend.service.GeminiClient;
import com.tvasw.backend.service.GoogleTokenVerifier;
import com.tvasw.backend.service.GoogleTokenVerifier.GoogleUser;
import com.tvasw.backend.service.TailscaleDevices;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.actuate.observability.AutoConfigureObservability;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.web.server.ResponseStatusException;

import java.util.Map;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;

@SpringBootTest(properties = {"spring.datasource.url=jdbc:h2:mem:consoletests",
    "tvasw.console.admin-emails=Boss@Example.com"})
@AutoConfigureMockMvc
@AutoConfigureObservability(tracing = false)
class ConsoleTests {

    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @MockitoBean GeminiClient gemini;
    @MockitoBean GoogleTokenVerifier google;
    @MockitoBean TailscaleDevices tailscale;

    @BeforeEach
    void fakeGoogle() {
        when(google.isConfigured()).thenReturn(true);
        when(google.clientId()).thenReturn("client-1");
        when(google.verify(anyString())).thenAnswer(inv -> {
            String cred = inv.getArgument(0);
            if (cred.startsWith("bad")) throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "nope");
            return new GoogleUser(cred, "Name of " + cred, null); // the credential is the email
        });
    }

    private MockHttpServletResponse send(MockHttpServletRequestBuilder req, String token, Object body) throws Exception {
        req.header("X-Forwarded-For", UUID.randomUUID().toString());
        if (token != null) req.header("Authorization", "Bearer " + token);
        if (body != null) req.contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsString(body));
        return mvc.perform(req).andReturn().getResponse();
    }

    private JsonNode tree(MockHttpServletResponse r) throws Exception {
        return json.readTree(r.getContentAsString());
    }

    private MockHttpServletResponse login(String email) throws Exception {
        return send(post("/api/console/auth/google"), null, Map.of("credential", email));
    }

    private String token(String email) throws Exception {
        MockHttpServletResponse r = login(email);
        assertEquals(200, r.getStatus(), r.getContentAsString());
        return tree(r).get("token").asText();
    }

    private long createServer(String admin, String name) throws Exception {
        assertEquals(201, send(post("/api/console/admin/servers"), admin,
            Map.of("name", name, "tailscaleIp", "100.64.0.1", "panelPort", 1)).getStatus());
        for (JsonNode s : tree(send(get("/api/console/admin/servers"), admin, null))) {
            if (s.get("name").asText().equals(name)) return s.get("id").asLong();
        }
        throw new AssertionError("server not listed");
    }

    @Test
    void configIsPublic() throws Exception {
        MockHttpServletResponse r = send(get("/api/console/auth/config"), null, null);
        assertEquals(200, r.getStatus());
        assertEquals("client-1", tree(r).get("googleClientId").asText());
    }

    @Test
    void onlyAdminsAndAssignedPeopleCanSignIn() throws Exception {
        assertEquals(403, login("stranger@example.com").getStatus());
        assertEquals(401, login("bad-token").getStatus());
        MockHttpServletResponse r = login("boss@example.com");
        assertEquals(200, r.getStatus());
        assertTrue(tree(r).get("user").get("admin").asBoolean());
    }

    @Test
    void clientSeesOnlyAssignedServers() throws Exception {
        String admin = token("boss@example.com");
        long mine = createServer(admin, "Client box");
        createServer(admin, "Other box");

        assertEquals(400, send(post("/api/console/admin/servers/" + mine + "/access"), admin,
            Map.of("email", "client@example.com", "linuxUser", "Bad User")).getStatus());
        assertEquals(201, send(post("/api/console/admin/servers/" + mine + "/access"), admin,
            Map.of("email", "Client@Example.com", "linuxUser", "client1")).getStatus());
        assertEquals(409, send(post("/api/console/admin/servers/" + mine + "/access"), admin,
            Map.of("email", "client@example.com", "linuxUser", "client1")).getStatus());

        String client = token("client@example.com");
        JsonNode me = tree(send(get("/api/console/me"), client, null));
        assertFalse(me.get("user").get("admin").asBoolean());
        assertEquals(1, me.get("servers").size());
        JsonNode server = me.get("servers").get(0);
        assertEquals("Client box", server.get("name").asText());
        assertEquals("ssh client1@100.64.0.1", server.get("sshCommand").asText());
        assertEquals("http://100.64.0.1:1", server.get("panelUrl").asText());

        // Clients can't use the admin API
        assertEquals(403, send(get("/api/console/admin/servers"), client, null).getStatus());
        assertEquals(403, send(post("/api/console/admin/servers"), client,
            Map.of("name", "x", "tailscaleIp", "100.64.0.2")).getStatus());

        // Removing the last server ends the session at once
        long accessId = tree(send(get("/api/console/admin/servers"), admin, null)).findValues("access").stream()
            .flatMap(a -> java.util.stream.StreamSupport.stream(a.spliterator(), false))
            .filter(a -> a.get("email").asText().equals("client@example.com")).findFirst().orElseThrow().get("id").asLong();
        assertEquals(204, send(delete("/api/console/admin/servers/" + mine + "/access/" + accessId), admin, null).getStatus());
        assertEquals(401, send(get("/api/console/me"), client, null).getStatus());
    }

    @Test
    void serverAddressMustBeTailscale() throws Exception {
        String admin = token("boss@example.com");
        assertEquals(400, send(post("/api/console/admin/servers"), admin,
            Map.of("name", "x", "tailscaleIp", "10.0.0.5")).getStatus());
        assertEquals(400, send(post("/api/console/admin/servers"), admin,
            Map.of("name", "x", "tailscaleIp", "100.200.0.5")).getStatus());
        assertEquals(400, send(post("/api/console/admin/servers"), admin,
            Map.of("name", "x", "tailscaleIp", "example.com")).getStatus());
    }

    @Test
    void consoleAndAppTokensAreSeparate() throws Exception {
        MockHttpServletResponse reg = send(post("/api/auth/register"), null,
            Map.of("name", "T", "email", "app@example.com", "password", "password1"));
        String appToken = tree(reg).get("token").asText();
        assertEquals(401, send(get("/api/console/me"), appToken, null).getStatus());

        String consoleToken = token("boss@example.com");
        assertEquals(401, send(get("/api/ai/projects"), consoleToken, null).getStatus());
        assertEquals(401, send(get("/api/console/me"), null, null).getStatus());
    }

    @Test
    void adminCanListTailscaleDevices() throws Exception {
        when(tailscale.list()).thenReturn(java.util.List.of(
            new TailscaleDevices.Device("prod-box", "100.64.9.1", "linux", java.util.List.of("tag:deployment-server"), true),
            new TailscaleDevices.Device("new-box", "100.64.9.2", "linux", java.util.List.of("tag:x"), false)));
        String admin = token("boss@example.com");
        assertEquals(201, send(post("/api/console/admin/servers"), admin,
            Map.of("name", "Prod", "tailscaleIp", "100.64.9.1")).getStatus());

        JsonNode list = tree(send(get("/api/console/admin/tailscale-devices"), admin, null));
        assertEquals(2, list.size());
        assertTrue(list.get(0).get("added").asBoolean());
        assertFalse(list.get(1).get("added").asBoolean());

        String granted = "dev@example.com";
        long id = createServer(admin, "Dev box");
        send(post("/api/console/admin/servers/" + id + "/access"), admin, Map.of("email", granted, "linuxUser", "dev"));
        assertEquals(403, send(get("/api/console/admin/tailscale-devices"), token(granted), null).getStatus());
    }
}
