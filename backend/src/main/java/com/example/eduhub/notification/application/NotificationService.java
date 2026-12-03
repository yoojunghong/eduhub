package com.example.eduhub.notification.application;

import com.example.eduhub.enrollment.domain.EnrollmentConfirmedEvent;
import com.example.eduhub.notification.domain.Notification;
import com.example.eduhub.notification.domain.NotificationRepository;
import java.time.Clock;
import java.time.OffsetDateTime;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

/** 알림 저장 (FR-09). 신청 트랜잭션이 끝난 뒤 호출되므로 새 트랜잭션에서 저장한다. */
@Service
public class NotificationService {

  private static final Logger log = LoggerFactory.getLogger(NotificationService.class);

  private final NotificationRepository notificationRepository;
  private final Clock clock;

  public NotificationService(NotificationRepository notificationRepository, Clock clock) {
    this.notificationRepository = notificationRepository;
    this.clock = clock;
  }

  @Transactional(propagation = Propagation.REQUIRES_NEW)
  public void record(EnrollmentConfirmedEvent event) {
    Notification saved =
        notificationRepository.save(Notification.of(event, OffsetDateTime.now(clock)));
    log.info(
        "notification saved: type={}, enrollmentId={}, employeeId={}",
        saved.getType(),
        saved.getEnrollmentId(),
        saved.getEmployeeId());
  }
}
