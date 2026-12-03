# 설계명세: 신청 확정·대기 승급 알림 (FR-09)

> 기준: 교재 6회차 따라하기 ②. 바탕: `docs/design/enrollment.md`(FR-04), `docs/design/waitlist-cancel.md`(FR-05·06).
> 처음에는 **DB 기록 + 로그**만 남기고, 메일·메신저 발송은 나중에 같은 이벤트에 붙일 수 있게 한다.

## 1. 요구사항 정리
| ID | 내용 | 이번 범위 |
|---|---|---|
| FR-09 | 신청 확정·대기 승급 시 알림을 남긴다 (처음에는 로그·DB 기록) | ✅ |
| FR-04 | 신청이 바로 확정(CONFIRMED)될 때 → 알림 `ENROLLMENT_CONFIRMED` | ✅ |
| FR-06·D-03 | 확정자 취소로 대기 1순위가 승급될 때 → 알림 `WAITLIST_PROMOTED` (승급 지점은 `EnrollmentService.promoteNext` 한 곳) | ✅ |
| FR-05 | 대기(WAITING)로 신청된 경우 | ✗ 알림 없음 (요구사항이 확정·승급만 말함) |
| D-04 | 정원 증가로 인한 승급 | ✗ 아직 기능 없음. 생기면 `promoteNext`를 거치게 해 같은 알림을 받는다 |
| NFR-07 | 도메인별 패키지 | 새 패키지 `notification` (`application`, `domain`) |
| 개인정보 | 로그에 이름·연락처를 남기지 않고 ID만 | ✅ |

**질문과 결정** (개발자 승인 필요)
1. **이벤트를 쓸 것인가** (교재 지시: "더 단순한 방법이 낫다면 제안")
   - 더 단순한 방법: `EnrollmentService`가 같은 트랜잭션 안에서 notification 행을 바로 저장. **DB 기록만이라면 이 쪽이 더 단순하고 더 강하다** (신청과 알림이 함께 커밋·롤백되어 알림 유실이 없음)
   - 그래도 **이벤트 + `AFTER_COMMIT`을 제안**한다. FR-09의 다음 단계는 메일·메신저 발송이고, 외부 발송은 트랜잭션 안에서 하면 안 된다(롤백된 신청에 "확정" 메일). 지금 이벤트로 나눠 두면 발송은 리스너 하나만 추가하면 된다. 신청 서비스는 알림 테이블을 모르게 된다(enrollment → notification 의존 없음)
   - 대가: 커밋 뒤 알림 저장이 실패하면 알림은 **유실**(로그만 남음). 신청은 영향 없음. 유실이 허용 안 되면 같은 트랜잭션 저장(아웃박스)으로 바꿔야 한다 → 7장
2. **알림 종류**: `ENROLLMENT_CONFIRMED`(바로 확정), `WAITLIST_PROMOTED`(대기→확정). 교재의 `reason: APPLIED | PROMOTED`를 저장 값으로 풀어 쓴 것
3. **문구**: 과정명과 회차 시작일을 넣는다. 리스너가 다시 조회하지 않게 이벤트에 과정명·시작일을 담는다
   - 확정: `'JPA 실전' 2026-12-10 회차 수강 신청이 확정되었습니다.`
   - 승급: `'JPA 실전' 2026-12-10 회차 대기에서 수강 확정으로 바뀌었습니다.`
   - (교재: 문구는 직접 다듬기 연습 — 구현 뒤 IDE에서 직접 고치셔도 된다)
4. **중복 방지**: 한 신청에 같은 종류 알림은 1건 → DB 유일 제약 `(enrollment_id, type)` (CLAUDE.md 6)
5. **조회 API·화면**: 이번에는 만들지 않는다 (교재 범위 "프론트 화면 하지 않음")

## 2. API
- **없음.** 기존 신청·취소 API의 요청·응답·상태 코드는 바뀌지 않는다 (알림 저장 실패도 응답에 영향 없음)

## 3. 스키마 — `V5__create_notification.sql`
```sql
CREATE TABLE notification (
    id            BIGSERIAL PRIMARY KEY,
    employee_id   BIGINT       NOT NULL,
    enrollment_id BIGINT       NOT NULL,
    type          VARCHAR(30)  NOT NULL,
    message       VARCHAR(200) NOT NULL,
    created_at    TIMESTAMPTZ  NOT NULL
);
-- FR-09: 한 신청에 같은 종류 알림은 1건
CREATE UNIQUE INDEX ux_notification_enrollment_type ON notification (enrollment_id, type);
-- 나중에 "내 알림" 조회용
CREATE INDEX idx_notification_employee ON notification (employee_id, id DESC);
```
- 교재 컬럼(id, employee_id, type, message, created_at)에 `enrollment_id`를 더했다 (어느 신청의 알림인지 추적 + 중복 방지)
- `employee_id`는 enrollment과 같게 FK 없음 (기존 규칙과 맞춤). `enrollment_id`도 FK 없음 (계획 단계 수정: 알림은 신청 뒤에 남는 기록이고, 기존 테스트들이 `enrollmentRepository.deleteAll()`로 정리하는데 FK가 있으면 알림 때문에 실패한다)
- V5는 현재 최대(V4) + 1. 다른 브랜치에 V5가 없음을 확인

## 4. 도메인·구조
```
enrollment.domain.EnrollmentConfirmedEvent   record(enrollmentId, employeeId, sessionId, courseTitle, startDate, Reason reason)
                                             enum Reason { APPLIED, PROMOTED }
enrollment.application.EnrollmentService     ApplicationEventPublisher 주입, 확정·승급 시 publishEvent
notification.domain.Notification             엔티티 (protected 생성자, static of(event, now)), NotificationType enum
notification.domain.NotificationRepository   JpaRepository
notification.application.NotificationListener  @Async("notificationExecutor") + @TransactionalEventListener(AFTER_COMMIT) — 실패를 잡아 로그만
notification.application.NotificationAsyncConfig  @EnableAsync, notificationExecutor (스레드 2, 대기열 500, 넘치면 버리고 WARN)
notification.application.NotificationService   record(event): @Transactional(REQUIRES_NEW) 저장 + INFO 로그
```
- 이벤트는 **발행하는 쪽(enrollment)** 이 소유한다. notification이 enrollment 이벤트를 구독 → 의존 방향 notification → enrollment 한쪽만
- 발행 위치 (두 곳 모두, 교재 체크리스트)
  - `enroll()`: `saveAndFlush` 성공 뒤, 상태가 CONFIRMED일 때만 `Reason.APPLIED`
  - `promoteNext()`: `next.promote()` 뒤 `Reason.PROMOTED` (지금 `// FR-09` 주석 자리)

## 5. 트랜잭션
```
[신청 트랜잭션] 회차 락 → 확인 → 저장 → publishEvent(아직 실행 안 함, 커밋 대기) → COMMIT
                                                                         │ 커밋 성공 시에만
[AFTER_COMMIT, 요청 스레드] 작업을 알림 전용 스레드 풀(notificationExecutor)에 넘기고 끝 → 요청 스레드는 연결을 바로 반납
[알림 스레드] NotificationListener.on(event)        (@Async("notificationExecutor"))
                 try { notificationService.record(event) }   ← 새 트랜잭션(REQUIRES_NEW)에서 저장 후 커밋
                 catch (RuntimeException e) { log.warn(종류·ID만) }
```
- **왜 AFTER_COMMIT**: 신청이 롤백되면(유일 인덱스 충돌, 락 타임아웃 등) 알림도 없어야 한다. 일반 `@EventListener`는 같은 트랜잭션에서 돌아 알림 실패가 신청까지 실패시킨다
- **왜 REQUIRES_NEW**: 리스너는 트랜잭션 밖에서 돌므로 저장에 자기 트랜잭션이 필요하다. 리스너와 저장을 다른 빈으로 나눈 것은 같은 클래스 안 호출이면 프록시를 거치지 않아 `@Transactional`이 적용되지 않기 때문
- **왜 @Async (최종 검토 S1, 2026-12-03 개발자 결정)**: Spring 6.2에서 AFTER_COMMIT 리스너는 `afterCompletion` 단계에서 실행되고, 이때 원래 트랜잭션의 연결은 아직 반납되지 않았다. 동기로 돌리면 요청 하나가 연결 1을 쥔 채 연결 2를 기다린다. 운영 풀(Hikari 기본 10)에서 확정이 10건 넘게 동시에 커밋되면 모두가 서로를 기다려 `connectionTimeout`(30초)까지 멈추고, 그동안 다른 요청도 연결을 못 얻어 500이 된다. 별도 스레드에서 돌리면 요청 스레드는 연결 1개만 쓰고 곧바로 반납한다
- **알림 스레드 풀**: 스레드 2개, 대기열 500. 대기열이 넘치면 **버리고 WARN 로그**(요청 스레드에서 대신 실행하는 CallerRuns는 위 문제를 되살리므로 쓰지 않는다). 종료 시 남은 작업을 최대 10초 기다린다 (EntityManagerFactory보다 먼저 끝난다는 보장은 없다. `@DependsOn("entityManagerFactory")`는 Flyway 순환 참조로 컨텍스트가 뜨지 않아 넣지 않았다 — 종료 직전 알림은 유실될 수 있음, 7장)
- **주의 (재검토 W-B)**: 이 풀이 애플리케이션의 유일한 `Executor` 빈이라 Spring Boot 기본 실행기(`applicationTaskExecutor`)가 만들어지지 않고 `@EnableAsync`는 전역이다. **이름 없는 `@Async`를 쓰지 않는다** — 쓰면 이 작은 풀에서 돌고 넘치면 버려진다. 다른 비동기 작업은 자기 executor를 만들어 이름으로 지정한다
- **왜 리스너가 예외를 잡나**: 비동기 스레드의 예외는 기본 처리기가 전체 스택·메시지(SQL·값 포함 가능)를 ERROR로 남긴다. 로그에는 ID만 남긴다는 원칙을 지키려고 직접 잡아 예외 종류와 ID만 WARN으로 남긴다 (참고: 동기 AFTER_COMMIT이어도 Spring 6.2는 afterCompletion 예외를 삼키고 ERROR 로그만 남기므로, 신청 응답이 500이 되지는 않는다 — 처음 설계의 "호출자에게 올라간다"는 틀린 설명이었다)
- **락과의 관계**: 알림 저장은 회차 락이 풀린 뒤(커밋 후)라 락 보유 시간이 늘지 않는다

## 6. 테스트 시나리오
`@SpringBootTest` + 내장 PostgreSQL (테스트 메서드에 `@Transactional`을 붙이지 않는다 — 붙이면 커밋이 없어 AFTER_COMMIT이 실행되지 않는다). 각 테스트 뒤 데이터 정리. 알림은 비동기라 "있다"는 제한 시간 안에 생길 때까지 기다리고, "없다"는 일정 시간 기다린 뒤 확인한다.

| # | 시나리오 | 기대 |
|---|---|---|
| 1 | 자리 있는 회차에 신청(확정) | notification 1건, `ENROLLMENT_CONFIRMED`, employee_id·enrollment_id 일치, 문구에 과정명 |
| 2 | 정원이 찬 회차에 신청(대기) | notification 0건 |
| 3 | 확정자가 취소(승급 기간 안) | 대기 1순위에게 `WAITLIST_PROMOTED` 1건, 취소한 사람에게는 없음 |
| 4 | 확정자가 시작 전날 취소(승급 없음, D-07) | 새 알림 0건 |
| 5 | **롤백**: 바깥 트랜잭션(`TransactionTemplate`) 안에서 `enroll()` 성공 뒤 예외로 롤백 | 신청 0건 **그리고** notification 0건 (실제 롤백을 만든다) |
| 6 | 알림 저장 실패: `NotificationService`를 `@MockitoSpyBean`으로 예외 던지게 | `enroll()`이 정상 반환, 신청은 저장됨, `notification failed` WARN 로그 있음(예외 메시지 없음) |
| 7 | 중복: 같은 enrollment_id·type 두 번 저장 | 유일 제약 위반 (Repository 테스트) |
| 8 | 기존 테스트 전체 (동시성 100명 포함) | 그대로 통과. 100명 테스트는 확정 수 = `ENROLLMENT_CONFIRMED` 수, 승급 동시성 테스트는 승급 수 = `WAITLIST_PROMOTED` 수 단언 추가 |
| 9 | **연결 풀보다 많은 동시 확정** (최종 검토 S1): 풀 5개, 스레드 20개, 정원 20 | 20건 모두 제한 시간(예: 10초) 안에 확정, 알림 20건. 동기 리스너로 되돌리면 이 테스트가 멈춰 실패해야 한다 |

## 7. 범위 밖·알려진 제한
- 메일·메신저 발송, 알림 조회 API·화면
- **유실 가능성**: 커밋 후 저장 실패(DB 일시 장애), 알림 대기열 초과(500건), 서버가 커밋 직후·대기열 처리 전에 죽으면 알림 기록이 남지 않는다. 확실히 남겨야 하면 **아웃박스**(같은 트랜잭션에 기록 → 별도 작업이 발송)로 바꾼다. 실제 발송을 붙일 때 다시 판단
- 관리자 대리 취소·정원 증가(D-04)로 인한 승급은 아직 기능이 없다. 생기면 `promoteNext`를 거치면 알림이 따라온다
