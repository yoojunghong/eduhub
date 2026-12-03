package com.example.eduhub.notification.application;

import java.util.concurrent.RejectedExecutionHandler;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.scheduling.annotation.EnableAsync;
import org.springframework.scheduling.concurrent.ThreadPoolTaskExecutor;

/**
 * 알림 기록 전용 스레드 풀. 알림은 요청 스레드가 아닌 이 풀에서 돈다(커밋 후 연결 풀 대기로 요청이 막히는 것을 방지). 큐가 가득 차면 호출자 스레드에서 실행하지
 * 않고(CallerRuns 금지) 버리고 경고만 남긴다.
 */
@Configuration
@EnableAsync
public class NotificationAsyncConfig {

  private static final Logger log = LoggerFactory.getLogger(NotificationAsyncConfig.class);

  @Bean(name = "notificationExecutor")
  public ThreadPoolTaskExecutor notificationExecutor() {
    ThreadPoolTaskExecutor executor = new ThreadPoolTaskExecutor();
    executor.setCorePoolSize(2);
    executor.setMaxPoolSize(2);
    executor.setQueueCapacity(500);
    executor.setThreadNamePrefix("notification-");
    executor.setWaitForTasksToCompleteOnShutdown(true);
    executor.setAwaitTerminationSeconds(10);
    RejectedExecutionHandler discard =
        (task, pool) -> log.warn("notification dropped: executor queue full");
    executor.setRejectedExecutionHandler(discard);
    return executor;
  }
}
