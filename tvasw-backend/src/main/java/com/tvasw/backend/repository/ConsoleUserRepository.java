package com.tvasw.backend.repository;

import com.tvasw.backend.model.ConsoleUser;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Optional;

public interface ConsoleUserRepository extends JpaRepository<ConsoleUser, Long> {
    Optional<ConsoleUser> findByEmail(String email);
}
