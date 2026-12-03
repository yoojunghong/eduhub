package com.example.eduhub.web;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import io.zonky.test.db.AutoConfigureEmbeddedDatabase;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;

/** web-root 가 빈 값이면 화면 서비스가 꺼지고 API는 정상 동작한다. */
@SpringBootTest(properties = "eduhub.web-root=")
@AutoConfigureMockMvc
@AutoConfigureEmbeddedDatabase(provider = AutoConfigureEmbeddedDatabase.DatabaseProvider.EMBEDDED)
@ActiveProfiles("test")
class FrontendDisabledTest {

  @Autowired private MockMvc mockMvc;

  @Test
  @DisplayName("화면 경로는 404, API는 정상")
  void disabled() throws Exception {
    mockMvc.perform(get("/")).andExpect(status().isNotFound());
    mockMvc.perform(get("/courses/1")).andExpect(status().isNotFound());
    mockMvc.perform(get("/api/v1/courses")).andExpect(status().isOk());
  }
}
