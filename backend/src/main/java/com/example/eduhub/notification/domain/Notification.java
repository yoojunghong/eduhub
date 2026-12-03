package com.example.eduhub.notification.domain;

import com.example.eduhub.enrollment.domain.EnrollmentConfirmedEvent;
import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import java.time.OffsetDateTime;
import java.util.Objects;

/** 알림 기록. 생성은 {@link #of} 정적 팩토리로만 한다. */
@Entity
public class Notification {

  static final int MESSAGE_MAX = 200;
  private static final String ELLIPSIS = "…";

  @Id
  @GeneratedValue(strategy = GenerationType.IDENTITY)
  private Long id;

  @Column(nullable = false)
  private Long employeeId;

  @Column(nullable = false)
  private Long enrollmentId;

  @Enumerated(EnumType.STRING)
  @Column(nullable = false, length = 30)
  private NotificationType type;

  @Column(nullable = false, length = MESSAGE_MAX)
  private String message;

  @Column(nullable = false)
  private OffsetDateTime createdAt;

  protected Notification() {}

  private Notification(
      Long employeeId,
      Long enrollmentId,
      NotificationType type,
      String message,
      OffsetDateTime now) {
    this.employeeId = employeeId;
    this.enrollmentId = enrollmentId;
    this.type = type;
    this.message = message;
    this.createdAt = now;
  }

  public static Notification of(EnrollmentConfirmedEvent event, OffsetDateTime now) {
    Objects.requireNonNull(event, "event");
    Objects.requireNonNull(now, "now");
    Objects.requireNonNull(event.courseTitle(), "courseTitle");
    Objects.requireNonNull(event.startDate(), "startDate");
    boolean promoted = event.reason() == EnrollmentConfirmedEvent.Reason.PROMOTED;
    NotificationType type =
        promoted ? NotificationType.WAITLIST_PROMOTED : NotificationType.ENROLLMENT_CONFIRMED;
    String suffix = promoted ? " 회차 대기에서 수강 확정으로 바뀌었습니다." : " 회차 수강 신청이 확정되었습니다.";
    String message = buildMessage(event.courseTitle(), event.startDate().toString(), suffix);
    return new Notification(event.employeeId(), event.enrollmentId(), type, message, now);
  }

  /** '<과정명>' <날짜><꼬리말>. 200자를 넘으면 과정명을 줄이고 …를 붙인다. */
  private static String buildMessage(String title, String date, String suffix) {
    String head = "'";
    String tail = "' " + date + suffix;
    int budget = MESSAGE_MAX - head.length() - tail.length();
    String shown = title;
    if (title.length() > budget) {
      int end = budget - ELLIPSIS.length();
      if (end > 0 && Character.isHighSurrogate(title.charAt(end - 1))) {
        end--;
      }
      shown = title.substring(0, Math.max(end, 0)) + ELLIPSIS;
    }
    return head + shown + tail;
  }

  public Long getId() {
    return id;
  }

  public Long getEmployeeId() {
    return employeeId;
  }

  public Long getEnrollmentId() {
    return enrollmentId;
  }

  public NotificationType getType() {
    return type;
  }

  public String getMessage() {
    return message;
  }

  public OffsetDateTime getCreatedAt() {
    return createdAt;
  }
}
