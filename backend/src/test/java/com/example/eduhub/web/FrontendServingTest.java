package com.example.eduhub.web;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.forwardedUrl;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.example.eduhub.TestAuth;
import io.zonky.test.db.AutoConfigureEmbeddedDatabase;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;

/** Step 4 W2: 백엔드가 jar 밖 화면 폴더(web-root)를 서비스한다. 화면 경로는 공개, API 보호는 그대로. */
@SpringBootTest
@AutoConfigureMockMvc
@AutoConfigureEmbeddedDatabase(provider = AutoConfigureEmbeddedDatabase.DatabaseProvider.EMBEDDED)
@ActiveProfiles("test")
class FrontendServingTest {

  private static final String INDEX = "<html><body>EDUHUB-SHELL</body></html>";
  private static final Path WEB_ROOT = createWebRoot();

  private static Path createWebRoot() {
    try {
      Path root = Files.createTempDirectory("eduhub-web");
      write(root.resolve("shell/index.html"), INDEX);
      write(root.resolve("shell/assets/app-abc123.js"), "console.log('app');");
      write(root.resolve("mfe/course/remoteEntry.js"), "console.log('remote');");
      write(root.resolve("mfe/course/assets/x-abc.js"), "console.log('x');");
      return root;
    } catch (IOException e) {
      throw new IllegalStateException(e);
    }
  }

  private static void write(Path file, String text) throws IOException {
    Files.createDirectories(file.getParent());
    Files.writeString(file, text, StandardCharsets.UTF_8);
  }

  @DynamicPropertySource
  static void webRoot(DynamicPropertyRegistry registry) {
    registry.add("eduhub.web-root", WEB_ROOT::toString);
  }

  @Autowired private MockMvc mockMvc;

  @Test
  @DisplayName("화면 경로는 토큰 없이 200으로 index.html을 돌려준다")
  void spaRoutes_forwardToIndex() throws Exception {
    for (String path :
        new String[] {
          "/",
          "/login",
          "/courses",
          "/courses/1",
          "/my/enrollments",
          "/admin",
          "/admin/courses/3",
          "/admin/sessions/25/roster"
        }) {
      // MockMvc 는 forward 를 실행하지 않으므로 포워드 대상만 확인하고, 그 대상의 본문은 아래에서 확인한다
      mockMvc.perform(get(path)).andExpect(status().isOk()).andExpect(forwardedUrl("/index.html"));
    }
    mockMvc
        .perform(get("/index.html"))
        .andExpect(status().isOk())
        .andExpect(content().string(INDEX));
  }

  @Test
  @DisplayName("진입 파일은 no-cache, 해시 assets는 1년 immutable")
  void cacheHeaders() throws Exception {
    mockMvc
        .perform(get("/mfe/course/remoteEntry.js"))
        .andExpect(status().isOk())
        .andExpect(header().string("Cache-Control", "no-cache"));
    mockMvc
        .perform(get("/index.html"))
        .andExpect(status().isOk())
        .andExpect(header().string("Cache-Control", "no-cache"));
    mockMvc
        .perform(get("/assets/app-abc123.js"))
        .andExpect(status().isOk())
        .andExpect(header().string("Cache-Control", "max-age=31536000, public, immutable"));
    mockMvc
        .perform(get("/mfe/course/assets/x-abc.js"))
        .andExpect(status().isOk())
        .andExpect(header().string("Cache-Control", "max-age=31536000, public, immutable"));
  }

  @Test
  @DisplayName("API 보호는 그대로: 토큰 없는 내 신청 401, 사원의 admin 403, 과정 목록 공개 200")
  void apiProtectionUnchanged() throws Exception {
    mockMvc.perform(get("/api/v1/me/enrollments")).andExpect(status().isUnauthorized());
    mockMvc
        .perform(get("/api/v1/admin/anything").with(TestAuth.employee(1)))
        .andExpect(status().isForbidden());
    mockMvc.perform(get("/api/v1/courses")).andExpect(status().isOk());
  }

  @Test
  @DisplayName("없는 API 경로는 index.html로 포워드되지 않는다")
  void unknownApi_notForwarded() throws Exception {
    mockMvc.perform(get("/api/v1/nope")).andExpect(status().isUnauthorized());
    mockMvc
        .perform(get("/api/v1/nope").with(TestAuth.employee(1)))
        .andExpect(status().isNotFound());
  }
}
