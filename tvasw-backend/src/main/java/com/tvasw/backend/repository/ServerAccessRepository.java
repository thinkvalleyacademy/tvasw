package com.tvasw.backend.repository;

import com.tvasw.backend.model.ServerAccess;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface ServerAccessRepository extends JpaRepository<ServerAccess, Long> {

    @EntityGraph(attributePaths = "server")
    List<ServerAccess> findByEmailOrderByServerNameAsc(String email);

    List<ServerAccess> findByServerIdOrderByEmailAsc(Long serverId);

    Optional<ServerAccess> findByIdAndServerId(Long id, Long serverId);

    boolean existsByServerIdAndEmail(Long serverId, String email);

    boolean existsByEmail(String email);

    long countByEmail(String email);

    void deleteByServerId(Long serverId);
}
