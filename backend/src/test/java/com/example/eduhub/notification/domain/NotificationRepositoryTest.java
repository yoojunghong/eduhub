package com.example.eduhub.notification.domain;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.example.eduhub.enrollment.domain.EnrollmentConfirmedEvent;
import com.example.eduhub.enrollment.domain.EnrollmentConfirmedEvent.Reason;
import io.zonky.test.db.AutoConfigureEmbeddedDatabase;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.test.context.ActiveProfiles;

@DataJpaTest
@AutoConfigureEmbeddedDatabase(provider = AutoConfigureEmbeddedDatabase.DatabaseProvider.EMBEDDED)
@ActiveProfiles("test")
class NotificationRepositoryTest {

  private static final OffsetDateTime NOW = OffsetDateTime.now();
  private static final LocalDate START = LocalDate.of(2026, 12, 10);

  @Autowired private NotificationRepository repository;

  private EnrollmentConfirmedEvent event(Long enrollmentId, String title, Reason reason) {
    return new EnrollmentConfirmedEvent(enrollmentId, 7L, 3L, title, START, reason);
  }

  @Test
  @DisplayName("신청 확정 알림은 종류·문구·ID를 담아 저장된다")
  void save_applied() {
    Notification saved =
        repository.saveAndFlush(Notification.of(event(1L, "JPA 실전", Reason.APPLIED), NOW));

    Notification found = repository.findById(saved.getId()).orElseThrow();
    assertThat(found.getType()).isEqualTo(NotificationType.ENROLLMENT_CONFIRMED);
    assertThat(found.getEmployeeId()).isEqualTo(7L);
    assertThat(found.getEnrollmentId()).isEqualTo(1L);
    assertThat(found.getMessage()).isEqualTo("'JPA 실전' 2026-12-10 회차 수강 신청이 확정되었습니다.");
  }

  @Test
  @DisplayName("승급 알림은 WAITLIST_PROMOTED와 승급 문구를 쓴다")
  void save_promoted() {
    Notification n = Notification.of(event(2L, "JPA 실전", Reason.PROMOTED), NOW);

    assertThat(n.getType()).isEqualTo(NotificationType.WAITLIST_PROMOTED);
    assertThat(n.getMessage()).isEqualTo("'JPA 실전' 2026-12-10 회차 대기에서 수강 확정으로 바뀌었습니다.");
  }

  @Test
  @DisplayName("과정명이 200자여도 문구는 200자를 넘지 않고 저장된다")
  void longTitle_isTruncated() {
    String title = "가".repeat(200);
    for (Reason reason : Reason.values()) {
      Notification saved =
          repository.saveAndFlush(
              Notification.of(event(10L + reason.ordinal(), title, reason), NOW));
      assertThat(saved.getMessage()).hasSizeLessThanOrEqualTo(200).contains("…");
      assertThat(saved.getMessage()).startsWith("'가가").contains("' 2026-12-10 회차");
    }
  }

  @Test
  @DisplayName("같은 신청·같은 종류 알림을 두 번 저장하면 유일 제약 위반")
  void duplicate_violatesUniqueIndex() {
    repository.saveAndFlush(Notification.of(event(5L, "JPA 실전", Reason.APPLIED), NOW));

    assertThatThrownBy(() ->
            repository.saveAndFlush(Notification.of(event(5L, "JPA 실전", Reason.APPLIED), NOW)))
        .isInstanceOf(DataIntegrityViolationException.class);
  }

  @Test
  @DisplayName("같은 신청이라도 종류가 다르면 저장된다")
  void sameEnrollment_differentType_ok() {
    repository.saveAndFlush(Notification.of(event(6L, "JPA 실전", Reason.APPLIED), NOW));
    repository.saveAndFlush(Notification.of(event(6L, "JPA 실전", Reason.PROMOTED), NOW));

    assertThat(repository.count()).isEqualTo(2);
  }
}
