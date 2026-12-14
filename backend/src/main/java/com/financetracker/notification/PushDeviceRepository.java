package com.financetracker.notification;

import java.util.List;
import java.util.UUID;

import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.Repository;
import org.springframework.data.repository.query.Param;

// Bare Repository like the others: every query names the user, except the cleanup of a token
// FCM itself reported gone.
public interface PushDeviceRepository extends Repository<PushDevice, UUID> {

    List<PushDevice> findAllByUserId(UUID userId);

    long countByUserId(UUID userId);

    // One statement: a new installation is added, a known one (the same token) moves to this
    // user. Selecting from users makes it a no-op (0) for a deleted account.
    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Query(value = """
            insert into push_devices (user_id, token)
            select id, :token from users where id = :userId
            on conflict (token) do update set user_id = excluded.user_id, registered_at = now()
            """, nativeQuery = true)
    int upsert(@Param("userId") UUID userId, @Param("token") String token);

    // Keeps the newest `keep` installations of a user, so old phones do not pile up.
    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Query(value = """
            delete from push_devices where user_id = :userId and id not in (
                select id from push_devices where user_id = :userId
                order by registered_at desc, id limit :keep)
            """, nativeQuery = true)
    int keepNewest(@Param("userId") UUID userId, @Param("keep") int keep);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Query("delete from PushDevice d where d.token = :token and d.userId = :userId")
    int deleteByTokenAndUser(@Param("token") String token, @Param("userId") UUID userId);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Query("delete from PushDevice d where d.token = :token")
    int deleteGone(@Param("token") String token);
}
