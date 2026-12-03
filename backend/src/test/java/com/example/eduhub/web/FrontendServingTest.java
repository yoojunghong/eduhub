package com.example.eduhub.web;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.forwardedUrl;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.example.eduhub.TestAuth;
import io.zonky.test.db.AutoConfigureEmbeddedDatabase;
import java.io.IOException;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Comparator;
import java.util.stream.Stream;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;

/** Step 4 W2: 백엔드가 jar 밖 화면 폴더(web-root)를 서비스한다. 화면 경로는 공개, API 보호는 그대로. */
@SpringBootTest
@AutoConfigureMockMvc
@AutoConfigureEmbeddedDatabase(provider = AutoConfigureEmbeddedDatabase.DatabaseProvider.EMBEDDED)
@ActiveProfiles("test")
class FrontendServingTest {

  private static final String INDEX = "<html><body>EDUHUB-SHELL</body></html>";
  private static final String SECRET = "TOP-SECRET-OUTSIDE-WEB-ROOT";
  // BASE/web 이 web-root, BASE/secret.txt 는 web-root 바로 위의 비밀 파일
  private static final Path BASE = createBase();
  private static final Path WEB_ROOT = createWebRoot();

  private static Path createBase() {
    try {
      return Files.createTempDirectory("eduhub-web");
    } catch (IOException e) {
      throw new IllegalStateException(e);
    }
  }

  @AfterAll
  static void cleanUp() throws IOException {
    try (Stream<Path> paths = Files.walk(BASE)) {
      paths.sorted(Comparator.reverseOrder()).forEach(p -> p.toFile().delete());
    }
  }

  private static Path createWebRoot() {
    try {
      write(BASE.resolve("secret.txt"), SECRET);
      Path root = BASE.resolve("web");
      write(root.resolve("shell/index.html"), INDEX);
      write(root.resolve("shell/main.js"), "console.log('main');");
      write(root.resolve("shell/assets/app-abc123.js"), "console.log('app');");
      write(root.resolve("mfe/course/remoteEntry.js"), "console.log('remote');");
      write(root.resolve("mfe/course/assets/x-abc.js"), "console.log('x');");
      write(root.resolve("mfe/enrollment/remoteEntry.js"), "console.log('enroll');");
      write(root.resolve("mfe/enrollment/assets/y-def.js"), "console.log('y');");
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
    mockMvc
        .perform(get("/mfe/enrollment/remoteEntry.js"))
        .andExpect(status().isOk())
        .andExpect(header().string("Cache-Control", "no-cache"))
        .andExpect(content().string("console.log('enroll');"));
    mockMvc
        .perform(get("/mfe/enrollment/assets/y-def.js"))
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

  @Test
  @DisplayName("/api 밖의 알 수 없는 경로는 토큰 없이 401(기본 거부), 화면용 admin 경로가 API 보호와 겹치지 않는다")
  void unknownNonApiPaths_requireAuth() throws Exception {
    mockMvc.perform(get("/actuator/health")).andExpect(status().isUnauthorized());
    mockMvc.perform(get("/foo")).andExpect(status().isUnauthorized());
    mockMvc.perform(get("/api/v1/admin/anything")).andExpect(status().isUnauthorized());
    mockMvc
        .perform(get("/api/v1/admin/anything").with(TestAuth.employee(1)))
        .andExpect(status().isForbidden());
  }

  @Test
  @DisplayName("/*.js: 셸 루트 파일만 no-cache로, assets 하위 파일은 루트에서 404")
  void rootJs() throws Exception {
    mockMvc
        .perform(get("/main.js"))
        .andExpect(status().isOk())
        .andExpect(header().string("Cache-Control", "no-cache"));
    mockMvc.perform(get("/app-abc123.js")).andExpect(status().isNotFound());
    mockMvc.perform(get("/assets/none.js")).andExpect(status().isNotFound());
    mockMvc
        .perform(get("/mfe/course/remoteEntry.js"))
        .andExpect(status().isOk())
        .andExpect(header().string("Cache-Control", "no-cache"));
  }

  private void assertEtagRule(String uri, Path file) throws Exception {
    String original = Files.readString(file);
    java.nio.file.attribute.FileTime originalTime = Files.getLastModifiedTime(file);
    try {
      MvcResult first = mockMvc.perform(get(uri)).andExpect(status().isOk()).andReturn();
      String etag = first.getResponse().getHeader("ETag");
      assertThat(etag).as(uri).isNotBlank();
      mockMvc.perform(get(uri).header("If-None-Match", etag)).andExpect(status().isNotModified());

      // 롤백: 다른 내용 + 과거 수정시각. 브라우저는 이전(미래) 시각으로 If-Modified-Since 를 보낸다
      Files.writeString(file, "ROLLED-BACK-OLD-CONTENT", StandardCharsets.UTF_8);
      Files.setLastModifiedTime(
          file, java.nio.file.attribute.FileTime.fromMillis(originalTime.toMillis() - 86_400_000L));
      String ifModifiedSince =
          java.time.format.DateTimeFormatter.RFC_1123_DATE_TIME.format(
              java.time.ZonedDateTime.now(java.time.ZoneOffset.UTC).plusDays(1));
      mockMvc
          .perform(
              get(uri).header("If-Modified-Since", ifModifiedSince).header("If-None-Match", etag))
          .andExpect(status().isOk())
          .andExpect(content().string("ROLLED-BACK-OLD-CONTENT"));
      mockMvc
          .perform(get(uri).header("If-Modified-Since", ifModifiedSince))
          .andExpect(status().isOk());
    } finally {
      Files.writeString(file, original, StandardCharsets.UTF_8);
      Files.setLastModifiedTime(file, originalTime);
    }
  }

  @Test
  @DisplayName("remoteEntry.js: ETag로만 304, 롤백(과거 시각·다른 내용)은 If-Modified-Since가 있어도 200")
  void remoteEntry_etagNotLastModified() throws Exception {
    assertEtagRule("/mfe/course/remoteEntry.js", WEB_ROOT.resolve("mfe/course/remoteEntry.js"));
  }

  @Test
  @DisplayName("index.html도 같은 ETag 규칙")
  void index_etagNotLastModified() throws Exception {
    assertEtagRule("/index.html", WEB_ROOT.resolve("shell/index.html"));
  }

  @Test
  @DisplayName("크기·수정 시각이 같고 내용만 다른 파일로 교체하면 이전 ETag의 If-None-Match는 200")
  void etag_isContentHash() throws Exception {
    Path file = WEB_ROOT.resolve("mfe/course/remoteEntry.js");
    String original = Files.readString(file);
    java.nio.file.attribute.FileTime time = Files.getLastModifiedTime(file);
    try {
      String etag =
          mockMvc
              .perform(get("/mfe/course/remoteEntry.js"))
              .andReturn()
              .getResponse()
              .getHeader("ETag");
      String changed = "X".repeat(original.length());
      Files.writeString(file, changed, StandardCharsets.UTF_8);
      Files.setLastModifiedTime(file, time);
      mockMvc
          .perform(get("/mfe/course/remoteEntry.js").header("If-None-Match", etag))
          .andExpect(status().isOk())
          .andExpect(content().string(changed));
    } finally {
      Files.writeString(file, original, StandardCharsets.UTF_8);
      Files.setLastModifiedTime(file, time);
    }
  }

  @Test
  @DisplayName("보관 폴더(course.prev, course.broken 등)는 토큰 없이 200이 아니다")
  void archiveFolders_notPublic() throws Exception {
    for (String dir :
        new String[] {"course.prev", "course.broken", "course.new", "enrollment.prev"}) {
      write(WEB_ROOT.resolve("mfe/" + dir + "/remoteEntry.js"), "OLD");
      write(WEB_ROOT.resolve("mfe/" + dir + "/assets/a.js"), "OLD");
      mockMvc.perform(get("/mfe/" + dir + "/remoteEntry.js")).andExpect(status().isUnauthorized());
      mockMvc.perform(get("/mfe/" + dir + "/assets/a.js")).andExpect(status().isUnauthorized());
    }
  }

  @Test
  @DisplayName("화면 경로는 HEAD도 토큰 없이 200, API는 HEAD도 401")
  void head_publicForFrontendOnly() throws Exception {
    mockMvc
        .perform(
            org.springframework.test.web.servlet.request.MockMvcRequestBuilders.head("/index.html"))
        .andExpect(status().isOk());
    mockMvc
        .perform(
            org.springframework.test.web.servlet.request.MockMvcRequestBuilders.head(
                "/mfe/course/remoteEntry.js"))
        .andExpect(status().isOk());
    mockMvc
        .perform(
            org.springframework.test.web.servlet.request.MockMvcRequestBuilders.head(
                "/api/v1/me/enrollments"))
        .andExpect(status().isUnauthorized());
  }

  private void assertStatusAndNoSecret(String uri, int expected) throws Exception {
    MvcResult r = mockMvc.perform(get(URI.create(uri))).andReturn();
    assertThat(r.getResponse().getStatus()).as(uri).isEqualTo(expected);
    assertThat(r.getResponse().getContentAsString()).as(uri).doesNotContain(SECRET);
  }

  @Test
  @DisplayName("API 경로 변형(끝 슬래시, 대소문자, 이중 슬래시)은 토큰 없이 401, 세미콜론은 firewall 이 400으로 거부")
  void apiPathVariants_notPublic() throws Exception {
    assertStatusAndNoSecret("/api/v1/me/enrollments/", 401);
    assertStatusAndNoSecret("/API/v1/me/enrollments", 401);
    assertStatusAndNoSecret("//api/v1/me/enrollments", 401);
    assertStatusAndNoSecret("/api;x=1/v1/me/enrollments", 400);
  }

  @Test
  @DisplayName("assets 경로 이동 시도는 400으로 거부되고 web-root 밖 파일 내용이 나오지 않는다")
  void pathTraversal_rejected() throws Exception {
    assertStatusAndNoSecret("/assets/../../x", 400);
    assertStatusAndNoSecret("/assets/%2e%2e/x", 400);
    assertStatusAndNoSecret("/assets/..%2f..%2fsecret.txt", 400);
    assertStatusAndNoSecret("/assets/../../secret.txt", 400);
    assertStatusAndNoSecret("/assets/%2e%2e/%2e%2e/secret.txt", 400);
  }
}
