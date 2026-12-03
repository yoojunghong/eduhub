package com.example.eduhub.notification.application;

import com.example.eduhub.enrollment.domain.EnrollmentConfirmedEvent;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Async;
import org.springframework.stereotype.Component;
import org.springframework.transaction.event.TransactionPhase;
import org.springframework.transaction.event.TransactionalEventListener;

/**
 * 확정 이벤트를 커밋 뒤에 별도 스레드(notificationExecutor)에서 받아 알림을 남긴다. 실패해도 신청에는 영향이 없다. 이 클래스에는 트랜잭션을 걸지 않는다.
 */
@Component
public class NotificationListener {

  private static final Logger log = LoggerFactory.getLogger(NotificationListener.class);

  private final NotificationService notificationService;

  public NotificationListener(NotificationService notificationService) {
    this.notificationService = notificationService;
  }

  @Async("notificationExecutor")
  @TransactionalEventListener(phase = TransactionPhase.AFTER_COMMIT)
  public void on(EnrollmentConfirmedEvent event) {
    try {
      notificationService.record(event);
    } catch (RuntimeException e) {
      log.warn(
          "notification failed: enrollmentId={}, error={}",
          event.enrollmentId(),
          e.getClass().getSimpleName());
      log.debug("notification failure detail: enrollmentId={}", event.enrollmentId(), e);
    }
  }
}
