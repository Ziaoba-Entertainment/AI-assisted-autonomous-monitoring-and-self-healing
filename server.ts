import express from "express";
import path from "path";
import { createServer as createViteServer } from "vite";
import axios from "axios";
import cors from "cors";
import dotenv from "dotenv";
import { spawn } from "child_process";
import fs from "fs";

fs.writeFileSync("/tmp/debug.log", "Server script loaded\n");
dotenv.config();

// Helper to start background processes
function startBackgroundProcess(command: string, args: string[], name: string) {
  fs.appendFileSync("./debug.log", `Starting ${name} with command: ${command} ${args.join(" ")}\n`);
  const logFile = `./opt/ziaoba-monitor/${name.toLowerCase().replace(" ", "_")}.log`;
  try {
    const out = fs.openSync(logFile, 'a');
    const err = fs.openSync(logFile, 'a');

    const proc = spawn(command, args, {
      stdio: ['ignore', out, err],
      env: { ...process.env, PYTHONUNBUFFERED: '1' }
    });

    proc.on('error', (err) => {
      fs.appendFileSync("./debug.log", `Failed to start ${name}: ${err.message}\n`);
    });

    proc.on('exit', (code) => {
      fs.appendFileSync("./debug.log", `${name} exited with code ${code}. Restarting in 10s...\n`);
      setTimeout(() => startBackgroundProcess(command, args, name), 10000);
    });

    return proc;
  } catch (e: any) {
    fs.appendFileSync("./debug.log", `Error in startBackgroundProcess for ${name}: ${e.message}\n`);
    return null;
  }
}

async function startServer() {
  const app = express();
  const PORT = 3000;

  // Try to start background services if they exist
  const venvPython = "/opt/ziaoba-monitor/venv/bin/python3";
  const systemPython = "/usr/bin/python3";
  const python = fs.existsSync(venvPython) ? venvPython : (fs.existsSync(systemPython) ? systemPython : "python3");

  if (fs.existsSync("/opt/ziaoba-monitor/exporters/ziaoba_exporter.py")) {
    startBackgroundProcess(python, ["/opt/ziaoba-monitor/exporters/ziaoba_exporter.py"], "Exporter");
  }

  if (fs.existsSync("/opt/ziaoba-monitor/agent/ziaoba_agent.py")) {
    // Ensure credentials exist for the agent
    if (!fs.existsSync("/etc/ziaoba")) fs.mkdirSync("/etc/ziaoba", { recursive: true });
    if (!fs.existsSync("/etc/ziaoba/gemini.env") && process.env.GEMINI_API_KEY) {
      fs.writeFileSync("/etc/ziaoba/gemini.env", `GEMINI_API_KEY=${process.env.GEMINI_API_KEY}`);
    }
    if (!fs.existsSync("/etc/ziaoba/redis.env")) {
      fs.writeFileSync("/etc/ziaoba/redis.env", "REDIS_HOST=127.0.0.1\nREDIS_PORT=6379\nREDIS_PASSWORD=");
    }
    
    startBackgroundProcess(python, ["/opt/ziaoba-monitor/agent/ziaoba_agent.py"], "AI Agent");
  }

  app.use(cors());
  app.use(express.json());

  // API Proxy Routes
  
  // Prometheus Proxy (with Mock Fallback)
  app.get("/api/prometheus/*", async (req, res) => {
    try {
      const url = `http://localhost:9090${req.url.replace("/api/prometheus", "")}`;
      const response = await axios.get(url, { timeout: 2000 });
      res.json(response.data);
    } catch (error: any) {
      // Mock fallback for healthy check
      if (req.url.includes("/-/healthy")) {
        return res.json({ status: "healthy", mock: true });
      }
      // Mock fallback for metrics query
      if (req.url.includes("/api/v1/query")) {
        try {
          // Try to fetch from exporter directly if prometheus is down
          const exporterRes = await axios.get("http://localhost:9200/metrics");
          const metrics = exporterRes.data;
          const query = req.query.query as string;
          
          // Very simple regex parser for the mock
          const match = metrics.match(new RegExp(`${query}\\s+([\\d\\.]+)`));
          const value = match ? match[1] : "0";
          
          return res.json({
            status: "success",
            data: {
              resultType: "vector",
              result: [{ metric: {}, value: [Date.now() / 1000, value] }]
            }
          });
        } catch {
          return res.json({ status: "success", data: { resultType: "vector", result: [] } });
        }
      }
      res.status(error.response?.status || 500).json({ error: error.message });
    }
  });

  // Loki Proxy (with Mock Fallback)
  app.get("/api/loki/*", async (req, res) => {
    try {
      const url = `http://localhost:3100${req.url.replace("/api/loki", "")}`;
      const response = await axios.get(url, { timeout: 2000 });
      res.json(response.data);
    } catch (error: any) {
      if (req.url.includes("/ready")) {
        return res.json({ status: "ready", mock: true });
      }
      res.status(error.response?.status || 500).json({ error: error.message });
    }
  });

  // Grafana Proxy
  app.get("/api/grafana/*", async (req, res) => {
    try {
      const url = `http://localhost:3005${req.url.replace("/api/grafana", "")}`;
      const response = await axios.get(url, {
        headers: {
          'Authorization': 'Basic YWRtaW46YWRtaW4=' // admin:admin
        }
      });
      res.json(response.data);
    } catch (error: any) {
      res.status(error.response?.status || 500).json({ error: error.message });
    }
  });

  // AI Agent Proxy
  app.get("/api/agent/*", async (req, res) => {
    try {
      const url = `http://localhost:9300${req.url.replace("/api/agent", "")}`;
      const response = await axios.get(url);
      res.json(response.data);
    } catch (error: any) {
      res.status(error.response?.status || 500).json({ error: error.message });
    }
  });

  // Health check for the dashboard itself
  app.get("/api/health", (req, res) => {
    res.json({ status: "ok", timestamp: new Date().toISOString() });
  });

  // Vite middleware for development
  if (process.env.NODE_ENV !== "production") {
    const vite = await createViteServer({
      server: { middlewareMode: true },
      appType: "spa",
    });
    app.use(vite.middlewares);
  } else {
    const distPath = path.join(process.cwd(), 'dist');
    app.use(express.static(distPath));
    app.get('*', (req, res) => {
      res.sendFile(path.join(distPath, 'index.html'));
    });
  }

  app.listen(PORT, "0.0.0.0", () => {
    console.log(`Dashboard server running on http://localhost:${PORT}`);
  });
}

startServer();
