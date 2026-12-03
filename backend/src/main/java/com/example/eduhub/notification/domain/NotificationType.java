package com.example.eduhub.notification.domain;

/** 알림 종류. 저장 값은 이름 그대로(STRING). */
public enum NotificationType {
  /** 신청이 바로 확정됨 */
  ENROLLMENT_CONFIRMED,
  /** 대기에서 확정으로 승급됨 */
  WAITLIST_PROMOTED
}
