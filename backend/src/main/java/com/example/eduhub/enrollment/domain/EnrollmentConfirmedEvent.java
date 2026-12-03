package com.example.eduhub.enrollment.domain;

import java.time.LocalDate;

/** 신청이 확정(바로 확정 또는 대기 승급)됐을 때 발행하는 이벤트. 리스너가 다시 조회하지 않도록 과정명·시작일을 담는다. 이름·연락처는 담지 않는다. */
public record EnrollmentConfirmedEvent(
    Long enrollmentId,
    Long employeeId,
    Long sessionId,
    String courseTitle,
    LocalDate startDate,
    Reason reason) {

  public enum Reason {
    /** 신청 시 바로 확정 */
    APPLIED,
    /** 대기에서 승급 */
    PROMOTED
  }
}
