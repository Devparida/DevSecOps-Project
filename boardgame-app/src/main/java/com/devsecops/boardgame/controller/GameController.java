package com.devsecops.boardgame.controller;

import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.ResponseBody;

import java.net.InetAddress;
import java.util.Map;

@Controller
public class GameController {

    @GetMapping("/")
    public String home(Model model) {
        String hostname = "unknown";
        try {
            hostname = InetAddress.getLocalHost().getHostName();
        } catch (Exception ignored) {
        }
        model.addAttribute("themeColor", "#1e293b");
        model.addAttribute("podName", hostname);
        model.addAttribute("version", "v1.0.0");
        return "index";
    }

    @GetMapping("/api/health")
    @ResponseBody
    public Map<String, String> health() {
        return Map.of("status", "UP", "service", "boardgame");
    }
}
