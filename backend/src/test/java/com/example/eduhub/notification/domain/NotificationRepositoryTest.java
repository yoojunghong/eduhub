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
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.EnumSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.orm.jpa.DataJpaTest;
import org.springframework.boot.test.autoconfigure.orm.jpa.TestEntityManager;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.test.context.ActiveProfiles;

@DataJpaTest
@AutoConfigureEmbeddedDatabase(provider = AutoConfigureEmbeddedDatabase.DatabaseProvider.EMBEDDED)
@ActiveProfiles("test")
class NotificationRepositoryTest {

  private static final OffsetDateTime NOW = OffsetDateTime.parse("2026-12-03T09:00:00+09:00");
  private static final LocalDate START = LocalDate.of(2026, 12, 10);

  @Autowired private NotificationRepository repository;
  @Autowired private TestEntityManager em;

  private static String tail(Reason reason) {
    return reason == Reason.PROMOTED
        ? "' 2026-12-10 회차 대기에서 수강 확정으로 바뀌었습니다."
        : "' 2026-12-10 회차 수강 신청이 확정되었습니다.";
  }

  /** 과정명에 쓸 수 있는 최대 글자 수 (전체 200자 - 앞 따옴표 - 꼬리) */
  private static int budget(Reason reason) {
    return 200 - 1 - tail(reason).length();
  }

  private Notification saveAndReload(String title, Reason reason) {
    Notification saved = repository.saveAndFlush(Notification.of(event(100L, title, reason), NOW));
    em.clear();
    return repository.findById(saved.getId()).orElseThrow();
  }

  @ParameterizedTest
  @EnumSource(Reason.class)
  @DisplayName("과정명이 정확히 허용 길이면 자르지 않고 200자로 저장된다")
  void title_exactlyBudget_notTruncated(Reason reason) {
    String title = "가".repeat(budget(reason));

    Notification found = saveAndReload(title, reason);

    assertThat(found.getMessage()).hasSize(200).doesNotContain("…");
    assertThat(found.getMessage()).isEqualTo("'" + title + tail(reason));
  }

  @ParameterizedTest
  @EnumSource(Reason.class)
  @DisplayName("과정명이 허용 길이보다 한 글자 길면 잘려 200자로 저장된다")
  void title_budgetPlusOne_truncated(Reason reason) {
    String title = "가".repeat(budget(reason) + 1);

    Notification found = saveAndReload(title, reason);

    assertThat(found.getMessage()).hasSize(200);
    assertThat(found.getMessage())
        .isEqualTo("'" + "가".repeat(budget(reason) - 1) + "…" + tail(reason));
  }

  @ParameterizedTest
  @EnumSource(Reason.class)
  @DisplayName("200자 과정명도 말줄임 뒤 날짜·꼬리가 온전히 남는다")
  void title_max200_keepsTail(Reason reason) {
    Notification found = saveAndReload("가".repeat(200), reason);

    assertThat(found.getMessage()).hasSize(200).contains("…" + tail(reason));
  }

  @ParameterizedTest
  @EnumSource(Reason.class)
  @DisplayName("자르는 위치가 서로게이트 쌍 가운데면 그 이모지를 통째로 버린다")
  void title_cutInsideSurrogatePair_dropsWholeEmoji(Reason reason) {
    int budget = budget(reason);
    // 잘림 위치(budget-1) 직전이 이모지의 앞 절반이 되도록 배치
    String title = "a".repeat(budget - 2) + "😀" + "b";
    assertThat(title).hasSize(budget + 1);

    Notification found = saveAndReload(title, reason);

    assertThat(found.getMessage()).isEqualTo("'" + "a".repeat(budget - 2) + "…" + tail(reason));
    assertThat(found.getMessage()).doesNotContain("😀").hasSize(199);
  }

  @Test
  @DisplayName("과정명·시작일이 null이면 거부한다")
  void of_nullTitleOrDate_rejected() {
    assertThatThrownBy(() -> Notification.of(event(1L, null, Reason.APPLIED), NOW))
        .isInstanceOf(NullPointerException.class);
    assertThatThrownBy(() ->
            Notification.of(
                new EnrollmentConfirmedEvent(1L, 7L, 3L, "JPA", null, Reason.APPLIED), NOW))
        .isInstanceOf(NullPointerException.class);
  }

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
