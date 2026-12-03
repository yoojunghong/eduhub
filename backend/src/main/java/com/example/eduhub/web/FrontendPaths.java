package com.example.eduhub.web;

/**
 * 화면(정적 파일·SPA 라우트)으로 공개하는 GET·HEAD 경로 목록. SecurityConfig 의 permitAll 이 이 목록을 쓴다. 화면 경로를 추가하면 여기에도
 * 추가하고 SpaForwardController·FrontendResourceConfig 와 맞춘다. 목록에 없는 /api 밖 경로는 인증이 필요하다(기본 거부).
 *
 * <p>mfe 앱을 추가하면 세 곳을 함께 고친다: 이 목록의 /mfe/앱/**, FrontendResourceConfig 의 앱 배열,
 * scripts/deploy-frontend.{ps1,sh} 의 앱 이름.
 */
public final class FrontendPaths {

  private FrontendPaths() {}

  public static final String[] PUBLIC_PATHS =
      new String[] {
        "/",
        "/index.html",
        "/*.js",
        "/assets/**",
        "/mfe/course/**",
        "/mfe/enrollment/**",
        "/login",
        "/courses",
        "/courses/**",
        "/my/**",
        "/admin/**"
      };
}
