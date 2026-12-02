package com.tvasw.backend.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.*;

import java.util.List;

// Website chat: the browser sends the recent conversation, nothing is stored
public record SiteChatRequest(@NotEmpty @Size(max = 20) List<@Valid @NotNull Turn> messages) {

    public record Turn(@NotNull @Pattern(regexp = "user|bot") String role,
                       @NotBlank @Size(max = 1000) String text) {}
}
