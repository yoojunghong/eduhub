package com.example.eduhub.notification;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;

import com.example.eduhub.course.domain.Course;
import com.example.eduhub.course.domain.CourseRepository;
import com.example.eduhub.course.domain.CourseSession;
import com.example.eduhub.course.domain.CourseSessionRepository;
import com.example.eduhub.enrollment.api.EnrollmentResponse;
import com.example.eduhub.enrollment.application.EnrollmentService;
import com.example.eduhub.enrollment.domain.Enrollment;
import com.example.eduhub.enrollment.domain.EnrollmentRepository;
import com.example.eduhub.notification.application.NotificationService;
import com.example.eduhub.notification.domain.Notification;
import com.example.eduhub.notification.domain.NotificationRepository;
import com.example.eduhub.notification.domain.NotificationType;
import io.zonky.test.db.AutoConfigureEmbeddedDatabase;
import java.time.Clock;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.bean.override.mockito.MockitoSpyBean;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * FR-09: 확정·승급 알림. AFTER_COMMIT 리스너는 커밋돼야 실행되므로 이 클래스와 메서드에는 @Transactional을 쓰지 않는다. 리스너는 커밋한 스레드에서
 * 동기 실행되어 대기 없이 바로 확인할 수 있다.
 */
@SpringBootTest
@AutoConfigureEmbeddedDatabase(provider = AutoConfigureEmbeddedDatabase.DatabaseProvider.EMBEDDED)
@ActiveProfiles("test")
class NotificationEventTest {

  private static final String TITLE = "알림 테스트 과정";

  @Autowired private EnrollmentService enrollmentService;
  @Autowired private EnrollmentRepository enrollmentRepository;
  @Autowired private NotificationRepository notificationRepository;
  @Autowired private CourseRepository courseRepository;
  @Autowired private CourseSessionRepository sessionRepository;
  @Autowired private TransactionTemplate tx;
  @Autowired private Clock clock;

  @MockitoSpyBean private NotificationService notificationService;

  @BeforeEach
  @AfterEach
  void clean() {
    notificationRepository.deleteAll();
    enrollmentRepository.deleteAll();
    sessionRepository.deleteAll();
    courseRepository.deleteAll();
  }

  private Long createSession(LocalDate start, int capacity) {
    return tx.execute(status -> {
      Course course = courseRepository.save(new Course(TITLE, "BACKEND", "설명"));
      return sessionRepository.save(course.addSession(start, "A동", capacity)).getId();
    });
  }

  private Long saveDirect(Long sessionId, Long employeeId, boolean confirmed) {
    return tx.execute(status -> {
      CourseSession session = sessionRepository.findById(sessionId).orElseThrow();
      OffsetDateTime now = OffsetDateTime.now(clock);
      Enrollment e =
          confirmed
              ? Enrollment.confirm(session, employeeId, now)
              : Enrollment.waiting(session, employeeId, now);
      return enrollmentRepository.save(e).getId();
    });
  }

  @Test
  @DisplayName("1. 확정 신청하면 확정 알림이 1건 남는다")
  void confirmedEnrollment_createsNotification() {
    Long sessionId = createSession(LocalDate.now(clock).plusDays(10), 2);

    EnrollmentResponse response = enrollmentService.enroll(sessionId, 1001L);

    List<Notification> all = notificationRepository.findAll();
    assertThat(all).hasSize(1);
    Notification n = all.get(0);
    assertThat(n.getType()).isEqualTo(NotificationType.ENROLLMENT_CONFIRMED);
    assertThat(n.getEmployeeId()).isEqualTo(1001L);
    assertThat(n.getEnrollmentId()).isEqualTo(response.id());
    assertThat(n.getMessage()).contains(TITLE);
  }

  @Test
  @DisplayName("2. 대기 신청에는 알림이 없다")
  void waitingEnrollment_noNotification() {
    Long sessionId = createSession(LocalDate.now(clock).plusDays(10), 2);
    enrollmentService.enroll(sessionId, 1L);
    enrollmentService.enroll(sessionId, 4L);
    notificationRepository.deleteAll();

    EnrollmentResponse waiting = enrollmentService.enroll(sessionId, 3L);

    assertThat(waiting.status()).isEqualTo("WAITING");
    assertThat(notificationRepository.count()).isZero();
  }

  @Test
  @DisplayName("3. 확정자가 취소하면 대기 1순위에게만 승급 알림이 간다")
  void cancelConfirmed_notifiesPromotedOnly() {
    Long sessionId = createSession(LocalDate.now(clock).plusDays(10), 2);
    Long confirmedId = enrollmentService.enroll(sessionId, 1L).id();
    enrollmentService.enroll(sessionId, 4L);
    Long waitingId = enrollmentService.enroll(sessionId, 2L).id();
    notificationRepository.deleteAll();

    enrollmentService.cancel(confirmedId, 1L);

    List<Notification> all = notificationRepository.findAll();
    assertThat(all).hasSize(1);
    Notification n = all.get(0);
    assertThat(n.getType()).isEqualTo(NotificationType.WAITLIST_PROMOTED);
    assertThat(n.getEmployeeId()).isEqualTo(2L);
    assertThat(n.getEnrollmentId()).isEqualTo(waitingId);
    assertThat(n.getMessage()).contains(TITLE);
    assertThat(all).noneMatch(x -> x.getEmployeeId().equals(1L));
  }

  @Test
  @DisplayName("4. 시작 전날 취소는 승급이 없어 새 알림도 없다")
  void cancelOnDayBeforeStart_noNotification() {
    // 신청은 시작 전날까지만 가능하므로 시작이 내일인 회차에는 신청을 직접 저장해 둔다
    Long sessionId = createSession(LocalDate.now(clock).plusDays(1), 2);
    Long confirmedId = saveDirect(sessionId, 1L, true);
    saveDirect(sessionId, 2L, false);

    enrollmentService.cancel(confirmedId, 1L);

    assertThat(notificationRepository.count()).isZero();
  }

  @Test
  @DisplayName("5. 트랜잭션이 롤백되면 신청도 알림도 남지 않는다")
  void rollback_noEnrollmentNoNotification() {
    Long sessionId = createSession(LocalDate.now(clock).plusDays(10), 2);

    assertThatThrownBy(() ->
            tx.execute(status -> {
              enrollmentService.enroll(sessionId, 1001L);
              throw new IllegalStateException("롤백 유도");
            }))
        .isInstanceOf(IllegalStateException.class);

    assertThat(enrollmentRepository.count()).isZero();
    verify(notificationService, never()).record(any());
    assertThat(notificationRepository.count()).isZero();
  }

  @Test
  @DisplayName("6. 알림 저장이 실패해도 신청은 정상 완료된다")
  void notificationFailure_doesNotAffectEnrollment() {
    Long sessionId = createSession(LocalDate.now(clock).plusDays(10), 2);
    doThrow(new IllegalStateException("저장 실패")).when(notificationService).record(any());

    EnrollmentResponse response = enrollmentService.enroll(sessionId, 1001L);

    assertThat(response.status()).isEqualTo("CONFIRMED");
    assertThat(enrollmentRepository.findById(response.id())).isPresent();
    assertThat(notificationRepository.count()).isZero();
  }
}
