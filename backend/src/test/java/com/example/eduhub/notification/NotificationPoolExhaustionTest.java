package com.example.eduhub.notification;

import static org.assertj.core.api.Assertions.assertThat;

import com.example.eduhub.course.domain.Course;
import com.example.eduhub.course.domain.CourseRepository;
import com.example.eduhub.course.domain.CourseSessionRepository;
import com.example.eduhub.enrollment.application.EnrollmentService;
import com.example.eduhub.enrollment.domain.EnrollmentRepository;
import com.example.eduhub.enrollment.domain.EnrollmentStatus;
import com.example.eduhub.notification.domain.Notification;
import com.example.eduhub.notification.domain.NotificationRepository;
import com.example.eduhub.notification.domain.NotificationType;
import com.zaxxer.hikari.HikariDataSource;
import io.zonky.test.db.AutoConfigureEmbeddedDatabase;
import java.time.Clock;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import javax.sql.DataSource;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.config.BeanPostProcessor;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * FR-09 시나리오 9: 운영과 비슷한 작은 연결 풀(5)에서 동시 확정이 몰려도 알림 때문에 요청이 막히지 않는다. 알림이 요청 스레드에서 동기로 돌면 커밋 중인 연결을 쥔
 * 채 두 번째 연결을 기다려 풀이 서로 막히고, connectionTimeout(3초) 뒤 실패한다.
 */
@SpringBootTest
@AutoConfigureEmbeddedDatabase(provider = AutoConfigureEmbeddedDatabase.DatabaseProvider.EMBEDDED)
@Import(NotificationPoolExhaustionTest.SmallPoolConfig.class)
@ActiveProfiles("test")
class NotificationPoolExhaustionTest {

  private static final int POOL_SIZE = 5;
  private static final int THREADS = 20;

  /** 이 테스트 전용: 풀 크기 5, 대기 3초의 Hikari 풀로 임베디드 DataSource를 감싼다. */
  @TestConfiguration(proxyBeanMethods = false)
  static class SmallPoolConfig {
    @Bean
    static BeanPostProcessor smallPoolPostProcessor() {
      return new BeanPostProcessor() {
        @Override
        public Object postProcessAfterInitialization(Object bean, String beanName) {
          if (!(bean instanceof DataSource delegate) || bean instanceof HikariDataSource) {
            return bean;
          }
          HikariDataSource pool = new HikariDataSource();
          pool.setDataSource(delegate);
          pool.setMaximumPoolSize(POOL_SIZE);
          pool.setMinimumIdle(POOL_SIZE);
          pool.setConnectionTimeout(3_000);
          pool.setPoolName("small-pool-test");
          try (var c = pool.getConnection()) {
            // 풀 초기화 트리거
          } catch (Exception e) {
            throw new IllegalStateException(e);
          }
          long deadline = System.currentTimeMillis() + 60_000;
          while (pool.getHikariPoolMXBean().getTotalConnections() < POOL_SIZE
              && System.currentTimeMillis() < deadline) {
            try {
              Thread.sleep(50);
            } catch (InterruptedException e) {
              Thread.currentThread().interrupt();
              break;
            }
          }
          return pool;
        }
      };
    }
  }

  @Autowired private EnrollmentService enrollmentService;
  @Autowired private EnrollmentRepository enrollmentRepository;
  @Autowired private NotificationRepository notificationRepository;
  @Autowired private CourseRepository courseRepository;
  @Autowired private CourseSessionRepository sessionRepository;
  @Autowired private TransactionTemplate tx;
  @Autowired private Clock clock;

  @BeforeEach
  @AfterEach
  void clean() {
    notificationRepository.deleteAll();
    enrollmentRepository.deleteAll();
    sessionRepository.deleteAll();
    courseRepository.deleteAll();
  }

  @Test
  @DisplayName("9. 연결 풀 5에서 20명이 동시에 확정돼도 전원 성공하고 알림 20건이 남는다")
  void smallPool_twentyConcurrentConfirms_noBlocking() throws Exception {
    Long sessionId =
        tx.execute(status -> {
          Course course = courseRepository.save(new Course("풀 고갈 테스트 과정", "BACKEND", "설명"));
          return sessionRepository
              .save(course.addSession(LocalDate.now(clock).plusDays(7), "A동", THREADS))
              .getId();
        });

    ExecutorService pool = Executors.newFixedThreadPool(THREADS);
    CountDownLatch ready = new CountDownLatch(THREADS);
    CountDownLatch start = new CountDownLatch(1);
    List<Throwable> failures = new ArrayList<>();
    try {
      List<Future<Throwable>> futures = new ArrayList<>();
      for (long employeeId = 1; employeeId <= THREADS; employeeId++) {
        long id = employeeId;
        Callable<Throwable> task =
            () -> {
              ready.countDown();
              start.await();
              try {
                enrollmentService.enroll(sessionId, id);
                return null;
              } catch (Throwable t) {
                return t;
              }
            };
        futures.add(pool.submit(task));
      }
      assertThat(ready.await(30, TimeUnit.SECONDS)).isTrue();
      start.countDown();
      for (Future<Throwable> f : futures) {
        Throwable t = f.get(10, TimeUnit.SECONDS);
        if (t != null) {
          failures.add(t);
        }
      }
    } finally {
      pool.shutdownNow();
    }

    assertThat(failures).as("예상 밖 예외: %s", failures).isEmpty();
    assertThat(
            enrollmentRepository.countBySessionIdAndStatus(sessionId, EnrollmentStatus.CONFIRMED))
        .isEqualTo(THREADS);

    long deadline = System.currentTimeMillis() + 10_000;
    long confirmedNotifications = 0;
    while (System.currentTimeMillis() < deadline) {
      confirmedNotifications =
          notificationRepository.findAll().stream()
              .map(Notification::getType)
              .filter(t -> t == NotificationType.ENROLLMENT_CONFIRMED)
              .count();
      if (confirmedNotifications == THREADS) {
        break;
      }
      Thread.sleep(50);
    }
    assertThat(confirmedNotifications).isEqualTo(THREADS);
  }
}
