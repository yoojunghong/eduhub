# 구현계획: 신청 확정·대기 승급 알림 (FR-09)

설계명세: `docs/design/notification.md` (2026-12-03 승인). 브랜치 `feature/fr-09-notification` (베이스 `chore/web-deploy`).
백엔드만. 프론트·API 변경 없음. 팀 절차: `.claude/skills/eduhub-api/SKILL.md` 1·2·4·5·8·10.

## 작업

| 작업 | 변경 파일 | 내용 | 완료 명령 |
|---|---|---|---|
| **N1 스키마·도메인** | `backend/src/main/resources/db/migration/V5__create_notification.sql`, `notification/domain/{Notification,NotificationType,NotificationRepository}.java`, `notification/package-info.java`, `enrollment/domain/EnrollmentConfirmedEvent.java`, 테스트 `notification/domain/NotificationRepositoryTest.java` | 설계 3장 SQL 그대로(FK 없음, `ux_notification_enrollment_type`, `idx_notification_employee`). `Notification`: `protected` 기본 생성자, setter 없음, `static of(EnrollmentConfirmedEvent, OffsetDateTime now)` — 종류·문구 결정(설계 1-3 문구). `NotificationType { ENROLLMENT_CONFIRMED, WAITLIST_PROMOTED }`, `@Enumerated(STRING)`. 이벤트 `record EnrollmentConfirmedEvent(Long enrollmentId, Long employeeId, Long sessionId, String courseTitle, LocalDate startDate, Reason reason)` + `enum Reason { APPLIED, PROMOTED }`. 테스트(`@DataJpaTest`+내장 PG): 저장·조회, 문구 두 종류, 같은 (enrollment_id, type) 두 번이면 `DataIntegrityViolationException` (시나리오 7) | `./gradlew test --tests "*notification*" spotlessCheck` |
| **N2 발행·리스너** | `enrollment/application/EnrollmentService.java`, `notification/application/{NotificationListener,NotificationService}.java`, 테스트 `notification/NotificationEventTest.java` | 서비스 생성자에 `ApplicationEventPublisher`. `enroll()`: `saveAndFlush` 결과가 CONFIRMED이면 `publishEvent(… APPLIED)` (예외 처리 try 밖에서 저장 결과로 판단). `promoteNext()`: `next.promote()` 뒤 `… PROMOTED` (`// FR-09` 주석 교체). `NotificationService.record(event)`: `@Transactional(propagation = REQUIRES_NEW)`, `save(Notification.of(event, now(clock)))`, INFO 로그 `notification saved: type={}, enrollmentId={}, employeeId={}`(이름·문구 없음). `NotificationListener.on(event)`: `@TransactionalEventListener(phase = AFTER_COMMIT)`, 트랜잭션 없음, `try { service.record(event) } catch (RuntimeException e) { log.warn("notification failed: enrollmentId={}, reason={}", …, e) }`. 테스트(`@SpringBootTest`+내장 PG+`@ActiveProfiles("test")`, 메서드에 `@Transactional` 금지, `@AfterEach`로 notification·enrollment·session·course 정리, 고정 Clock은 기존 테스트 방식 참고): 설계 6장 시나리오 1~6 | `./gradlew test spotlessCheck` (전체 — 기존 동시성 테스트 포함 통과) |

| **N3 비동기 전환 (최종 검토 S1·W1·W2 반영)** | `notification/application/{NotificationListener,NotificationAsyncConfig}.java`, `notification/NotificationEventTest.java`, 새 `notification/NotificationPoolExhaustionTest.java`, `enrollment/EnrollmentConcurrencyTest.java`·`EnrollmentWaitlistConcurrencyTest.java`(단언 추가만) | 설계 5장(2026-12-03 개정): 리스너에 `@Async("notificationExecutor")`, 전용 `ThreadPoolTaskExecutor`(스레드 2, 대기열 500, 넘치면 버리고 WARN — CallerRuns 금지, 종료 시 10초 대기). 테스트는 비동기 대기(제한 시간 폴링, "없음"은 일정 시간 뒤 확인), 시나리오 6에 `OutputCaptureExtension`으로 WARN 존재·예외 메시지 미포함 단언, 시나리오 9(풀 5·스레드 20·정원 20 → 10초 안에 전원 확정·알림 20건), 동시성 테스트에 알림 건수 단언 | `./gradlew test spotlessCheck` + 시나리오 9가 동기 리스너에서 실패함을 한 번 확인 |

**순서**: N1 → reviewer → N2 → reviewer → critical-reviewer(S1) → N3 → reviewer → critical-reviewer 재검토 → push
(N2가 N1에 의존해 병렬 없음. 두 작업 모두 같은 체크아웃에서 순서대로)

## 위험 영역
- **AFTER_COMMIT 미실행 착각**: `@DataJpaTest`·`@Transactional` 테스트는 커밋하지 않아 리스너가 돌지 않는다 → N2 테스트는 반드시 `@SpringBootTest`, 트랜잭션 없이
- **롤백 테스트가 진짜 롤백인지**: `TransactionTemplate.execute` 안에서 `enroll()` 성공 → 이어서 예외(또는 `setRollbackOnly`) → 신청 0건·알림 0건 둘 다 확인
- **REQUIRES_NEW가 프록시를 거치는지**: 리스너와 저장을 다른 빈으로. 리스너 안에서 `this.record()` 금지
- **기존 테스트 영향**: `EnrollmentServiceTest`(`@DataJpaTest` + `@Import(EnrollmentService)`)는 생성자 인자가 늘어도 `ApplicationEventPublisher`는 컨텍스트가 제공. 다른 `@SpringBootTest`의 정리 순서는 FK가 없어 영향 없음. 단 남은 notification 행이 N2 테스트의 건수 확인을 흐리지 않게 N2 테스트는 시작 전 `notificationRepository.deleteAll()`
- **연결 풀**: 동시성 테스트(100명)에서 커밋 직후 연결을 하나 더 쓴다. 실패해도 로그만 남고 신청은 통과해야 한다 → 기존 동시성 테스트 통과로 확인
- **개인정보**: 로그·문구에 이름 없음 (과정명·날짜·ID만)
- **Flyway**: V5 중복 없음 확인 (`ls src/main/resources/db/migration`)

## 규모
새 파일 9개 + 수정 1개 + SQL 1개, 백엔드 한 계층대(도메인·서비스·테스트) → CLAUDE.md 절차 5에 따라 이 계획으로 승인 요청
