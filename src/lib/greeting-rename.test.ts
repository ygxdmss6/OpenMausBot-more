import { describe, expect, it } from "vitest";
import { syncSetupGreetingName } from "./transcript-derivations";

describe("syncSetupGreetingName", () => {
  it("replaces an outdated bot name in Simplified Chinese greetings", () => {
    expect(syncSetupGreetingName("你好，我是 Momo。你希望我帮你做什么？", "测试助手"))
      .toBe("你好，我是 测试助手。你希望我帮你做什么？");
    expect(syncSetupGreetingName("你好 小明，我是 Momo。你希望我帮你做什么？", "研究搭档"))
      .toBe("你好 小明，我是 研究搭档。你希望我帮你做什么？");
  });

  it("replaces an outdated bot name in English and Traditional Chinese greetings", () => {
    expect(syncSetupGreetingName("Hi, I'm Momo. What would you like me to do?", "Code Buddy"))
      .toBe("Hi, I'm Code Buddy. What would you like me to do?");
    expect(syncSetupGreetingName("Hi Alex, I'm Momo. What would you like me to do?", "Code Buddy"))
      .toBe("Hi Alex, I'm Code Buddy. What would you like me to do?");
    expect(syncSetupGreetingName("嗨，我是 Momo。你想要我幫你做什麼？", "測試助手"))
      .toBe("嗨，我是 測試助手。你想要我幫你做什麼？");
  });

  it("leaves non-greeting messages and blank target names untouched", () => {
    const regular = "你好，我是 Momo，今天帮你整理了 3 份文档。";
    expect(syncSetupGreetingName(regular, "测试助手")).toBe(regular);
    expect(syncSetupGreetingName("你好，我是 Momo。你希望我帮你做什么？", "   "))
      .toBe("你好，我是 Momo。你希望我帮你做什么？");
  });
});
