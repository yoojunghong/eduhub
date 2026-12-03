package com.example.eduhub.web;

import org.springframework.boot.autoconfigure.condition.ConditionalOnExpression;
import org.springframework.stereotype.Controller;
import org.springframework.web.bind.annotation.GetMapping;

/** 화면 라우트를 새로고침·직접 접속해도 셸의 index.html 이 열리게 한다(브라우저 라우터가 경로를 처리). API 경로는 포함하지 않는다. */
@Controller
@ConditionalOnExpression("!'${eduhub.web-root:}'.isBlank()")
public class SpaForwardController {

  @GetMapping({"/", "/login", "/courses", "/courses/**", "/my/**", "/admin/**"})
  public String forwardToIndex() {
    return "forward:/index.html";
  }
}
