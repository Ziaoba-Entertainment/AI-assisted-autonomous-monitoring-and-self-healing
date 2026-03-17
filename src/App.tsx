import React, { useState, useEffect } from "react";
import { 
  LayoutDashboard, 
  Activity, 
  FileText, 
  Bot, 
  Settings, 
  AlertTriangle, 
  CheckCircle2, 
  XCircle,
  RefreshCw,
  Database,
  Server,
  Cpu,
  HardDrive
} from "lucide-react";
import { 
  LineChart, 
  Line, 
  XAxis, 
  YAxis, 
  CartesianGrid, 
  Tooltip, 
  ResponsiveContainer,
  AreaChart,
  Area
} from "recharts";
import { cn } from "./lib/utils";

// --- Types ---

interface ServiceStatus {
  name: string;
  status: "ok" | "error" | "warning" | "loading";
  uptime?: string;
  version?: string;
}

interface Alert {
  timestamp: number;
  alert: string;
  diagnosis: string;
  action: string;
  outcome: "success" | "info" | "error";
}

// --- Mock Data (Fallback) ---
const MOCK_METRICS = [
  { time: "10:00", fillRate: 95, queue: 12 },
  { time: "10:15", fillRate: 92, queue: 15 },
  { time: "10:30", fillRate: 88, queue: 25 },
  { time: "10:45", fillRate: 94, queue: 18 },
  { time: "11:00", fillRate: 96, queue: 10 },
];

export default function App() {
  const [activeTab, setActiveTab] = useState("overview");
  const [services, setServices] = useState<ServiceStatus[]>([
    { name: "Prometheus", status: "loading" },
    { name: "Loki", status: "loading" },
    { name: "Grafana", status: "loading" },
    { name: "Ziaoba Exporter", status: "loading" },
    { name: "AI Agent", status: "loading" },
  ]);
  const [history, setHistory] = useState<Alert[]>([]);
  const [metrics, setMetrics] = useState(MOCK_METRICS);
  const [isRefreshing, setIsRefreshing] = useState(false);

  const fetchStatus = async () => {
    setIsRefreshing(true);
    try {
      // In a real app, we'd fetch from our proxy API
      // For now, we simulate the health checks
      const newServices: ServiceStatus[] = await Promise.all(
        services.map(async (s) => {
          try {
            let endpoint = "";
            if (s.name === "Prometheus") endpoint = "/api/prometheus/-/healthy";
            if (s.name === "Loki") endpoint = "/api/loki/ready";
            if (s.name === "AI Agent") endpoint = "/api/agent/health";
            if (s.name === "Ziaoba Exporter") endpoint = "/api/prometheus/api/v1/targets"; // Check if target is up

            if (!endpoint) return { ...s, status: "ok" as const };

            const res = await fetch(endpoint);
            if (res.ok) return { ...s, status: "ok" as const };
            return { ...s, status: "error" as const };
          } catch {
            return { ...s, status: "error" as const };
          }
        })
      );
      setServices(newServices);

      // Fetch AI Agent History
      const historyRes = await fetch("/api/agent/history");
      if (historyRes.ok) {
        const historyData = await historyRes.json();
        setHistory(historyData);
      }
    } catch (error) {
      console.error("Failed to fetch status", error);
    } finally {
      setIsRefreshing(false);
    }
  };

  const fetchMetrics = async () => {
    try {
      // Fetch Ad Fill Rate
      const fillRateRes = await fetch("/api/prometheus/api/v1/query?query=ziaoba_ad_fill_rate");
      const queueRes = await fetch("/api/prometheus/api/v1/query?query=ziaoba_transcode_queue_depth");

      if (fillRateRes.ok && queueRes.ok) {
        const fillRateData = await fillRateRes.json();
        const queueData = await queueRes.json();

        // For simplicity, we'll just take the current value and append it to our local state
        // In a real app, we'd fetch a range query
        const now = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
        const newFillRate = parseFloat(fillRateData.data.result[0]?.value[1] || "0");
        const newQueue = parseFloat(queueData.data.result[0]?.value[1] || "0");

        setMetrics(prev => {
          const updated = [...prev, { time: now, fillRate: newFillRate, queue: newQueue }];
          return updated.slice(-10); // Keep last 10 points
        });
      }
    } catch (error) {
      console.error("Failed to fetch metrics", error);
    }
  };

  useEffect(() => {
    fetchStatus();
    fetchMetrics();
    const interval = setInterval(() => {
      fetchStatus();
      fetchMetrics();
    }, 30000);
    return () => clearInterval(interval);
  }, []);

  return (
    <div className="flex h-screen bg-[#0a0a0a] text-zinc-400 font-sans selection:bg-emerald-500/30">
      {/* Sidebar */}
      <aside className="w-64 border-r border-white/5 flex flex-col bg-[#0d0d0d]">
        <div className="p-6 flex items-center gap-3 border-bottom border-white/5">
          <div className="w-8 h-8 bg-emerald-500 rounded-lg flex items-center justify-center">
            <Activity className="text-black w-5 h-5" />
          </div>
          <h1 className="text-white font-bold tracking-tight text-lg">Ziaoba Monitor</h1>
        </div>

        <nav className="flex-1 p-4 space-y-2">
          <NavItem 
            icon={<LayoutDashboard size={18} />} 
            label="Overview" 
            active={activeTab === "overview"} 
            onClick={() => setActiveTab("overview")} 
          />
          <NavItem 
            icon={<Activity size={18} />} 
            label="Metrics" 
            active={activeTab === "metrics"} 
            onClick={() => setActiveTab("metrics")} 
          />
          <NavItem 
            icon={<FileText size={18} />} 
            label="Logs" 
            active={activeTab === "logs"} 
            onClick={() => setActiveTab("logs")} 
          />
          <NavItem 
            icon={<Bot size={18} />} 
            label="AI Agent" 
            active={activeTab === "agent"} 
            onClick={() => setActiveTab("agent")} 
          />
        </nav>

        <div className="p-4 border-t border-white/5">
          <NavItem 
            icon={<Settings size={18} />} 
            label="Settings" 
            active={activeTab === "settings"} 
            onClick={() => setActiveTab("settings")} 
          />
        </div>
      </aside>

      {/* Main Content */}
      <main className="flex-1 overflow-y-auto p-8">
        <header className="flex justify-between items-center mb-8">
          <div>
            <h2 className="text-2xl font-semibold text-white tracking-tight">
              {activeTab.charAt(0).toUpperCase() + activeTab.slice(1)}
            </h2>
            <p className="text-sm text-zinc-500 mt-1">Real-time infrastructure monitoring and AI operations.</p>
          </div>
          <button 
            onClick={fetchStatus}
            disabled={isRefreshing}
            className="flex items-center gap-2 px-4 py-2 bg-white/5 hover:bg-white/10 border border-white/10 rounded-lg transition-all disabled:opacity-50"
          >
            <RefreshCw className={cn("w-4 h-4", isRefreshing && "animate-spin")} />
            <span className="text-sm font-medium">Refresh</span>
          </button>
        </header>

        {activeTab === "overview" && (
          <div className="space-y-8">
            {/* Status Grid */}
            <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 xl:grid-cols-5 gap-4">
              {services.map((service) => (
                <StatusCard key={service.name} {...service} />
              ))}
            </div>

            {/* Charts Section */}
            <div className="grid grid-cols-1 lg:grid-cols-2 gap-8">
              <div className="bg-[#0d0d0d] border border-white/5 rounded-2xl p-6">
                <div className="flex justify-between items-center mb-6">
                  <h3 className="text-white font-medium flex items-center gap-2">
                    <Activity className="text-emerald-500 w-4 h-4" />
                    Ad Fill Rate (%)
                  </h3>
                  <span className="text-xs text-zinc-500 font-mono uppercase tracking-widest">Last 1 Hour</span>
                </div>
                <div className="h-[240px] w-full">
                  <ResponsiveContainer width="100%" height="100%">
                    <AreaChart data={metrics}>
                      <defs>
                        <linearGradient id="colorFill" x1="0" y1="0" x2="0" y2="1">
                          <stop offset="5%" stopColor="#10b981" stopOpacity={0.3}/>
                          <stop offset="95%" stopColor="#10b981" stopOpacity={0}/>
                        </linearGradient>
                      </defs>
                      <CartesianGrid strokeDasharray="3 3" stroke="#ffffff05" vertical={false} />
                      <XAxis dataKey="time" stroke="#ffffff20" fontSize={12} tickLine={false} axisLine={false} />
                      <YAxis stroke="#ffffff20" fontSize={12} tickLine={false} axisLine={false} domain={[0, 100]} />
                      <Tooltip 
                        contentStyle={{ backgroundColor: '#141414', border: '1px solid #ffffff10', borderRadius: '8px' }}
                        itemStyle={{ color: '#10b981' }}
                      />
                      <Area type="monotone" dataKey="fillRate" stroke="#10b981" fillOpacity={1} fill="url(#colorFill)" strokeWidth={2} />
                    </AreaChart>
                  </ResponsiveContainer>
                </div>
              </div>

              <div className="bg-[#0d0d0d] border border-white/5 rounded-2xl p-6">
                <div className="flex justify-between items-center mb-6">
                  <h3 className="text-white font-medium flex items-center gap-2">
                    <Database className="text-indigo-500 w-4 h-4" />
                    Transcode Queue Depth
                  </h3>
                  <span className="text-xs text-zinc-500 font-mono uppercase tracking-widest">Real-time</span>
                </div>
                <div className="h-[240px] w-full">
                  <ResponsiveContainer width="100%" height="100%">
                    <LineChart data={metrics}>
                      <CartesianGrid strokeDasharray="3 3" stroke="#ffffff05" vertical={false} />
                      <XAxis dataKey="time" stroke="#ffffff20" fontSize={12} tickLine={false} axisLine={false} />
                      <YAxis stroke="#ffffff20" fontSize={12} tickLine={false} axisLine={false} />
                      <Tooltip 
                        contentStyle={{ backgroundColor: '#141414', border: '1px solid #ffffff10', borderRadius: '8px' }}
                        itemStyle={{ color: '#6366f1' }}
                      />
                      <Line type="stepAfter" dataKey="queue" stroke="#6366f1" strokeWidth={2} dot={false} />
                    </LineChart>
                  </ResponsiveContainer>
                </div>
              </div>
            </div>

            {/* AI Agent History */}
            <div className="bg-[#0d0d0d] border border-white/5 rounded-2xl overflow-hidden">
              <div className="p-6 border-b border-white/5 flex justify-between items-center">
                <h3 className="text-white font-medium flex items-center gap-2">
                  <Bot className="text-amber-500 w-4 h-4" />
                  AI Agent Activity Log
                </h3>
                <button className="text-xs text-emerald-500 hover:underline">View All</button>
              </div>
              <div className="overflow-x-auto">
                <table className="w-full text-left border-collapse">
                  <thead>
                    <tr className="text-xs font-mono uppercase tracking-widest text-zinc-500 border-b border-white/5">
                      <th className="px-6 py-4 font-normal">Timestamp</th>
                      <th className="px-6 py-4 font-normal">Alert</th>
                      <th className="px-6 py-4 font-normal">Diagnosis</th>
                      <th className="px-6 py-4 font-normal">Action</th>
                      <th className="px-6 py-4 font-normal">Outcome</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-white/5">
                    {history.length > 0 ? history.map((item, idx) => (
                      <tr key={idx} className="hover:bg-white/[0.02] transition-colors group">
                        <td className="px-6 py-4 text-sm font-mono">{new Date(item.timestamp * 1000).toLocaleTimeString()}</td>
                        <td className="px-6 py-4 text-sm text-white font-medium">{item.alert}</td>
                        <td className="px-6 py-4 text-sm max-w-md truncate text-zinc-500 group-hover:text-zinc-300">{item.diagnosis}</td>
                        <td className="px-6 py-4 text-sm font-mono text-zinc-400">{item.action}</td>
                        <td className="px-6 py-4">
                          <span className={cn(
                            "px-2 py-1 rounded-full text-[10px] font-bold uppercase tracking-tighter",
                            item.outcome === "success" ? "bg-emerald-500/10 text-emerald-500" : 
                            item.outcome === "error" ? "bg-red-500/10 text-red-500" : "bg-blue-500/10 text-blue-500"
                          )}>
                            {item.outcome}
                          </span>
                        </td>
                      </tr>
                    )) : (
                      <tr>
                        <td colSpan={5} className="px-6 py-12 text-center text-zinc-600 italic">No recent activity detected.</td>
                      </tr>
                    )}
                  </tbody>
                </table>
              </div>
            </div>
          </div>
        )}

        {activeTab === "metrics" && (
          <div className="grid grid-cols-1 md:grid-cols-2 gap-8">
            <div className="bg-[#0d0d0d] border border-white/5 rounded-2xl p-6">
              <div className="flex justify-between items-center mb-6">
                <h3 className="text-white font-medium flex items-center gap-2">
                  <Activity className="text-emerald-500 w-4 h-4" />
                  Ad Fill Rate (%)
                </h3>
              </div>
              <div className="h-[300px] w-full">
                <ResponsiveContainer width="100%" height="100%">
                  <AreaChart data={metrics}>
                    <defs>
                      <linearGradient id="colorFill" x1="0" y1="0" x2="0" y2="1">
                        <stop offset="5%" stopColor="#10b981" stopOpacity={0.3}/>
                        <stop offset="95%" stopColor="#10b981" stopOpacity={0}/>
                      </linearGradient>
                    </defs>
                    <CartesianGrid strokeDasharray="3 3" stroke="#ffffff05" vertical={false} />
                    <XAxis dataKey="time" stroke="#ffffff20" fontSize={12} tickLine={false} axisLine={false} />
                    <YAxis stroke="#ffffff20" fontSize={12} tickLine={false} axisLine={false} domain={[0, 100]} />
                    <Tooltip 
                      contentStyle={{ backgroundColor: '#141414', border: '1px solid #ffffff10', borderRadius: '8px' }}
                      itemStyle={{ color: '#10b981' }}
                    />
                    <Area type="monotone" dataKey="fillRate" stroke="#10b981" fillOpacity={1} fill="url(#colorFill)" strokeWidth={2} />
                  </AreaChart>
                </ResponsiveContainer>
              </div>
            </div>

            <div className="bg-[#0d0d0d] border border-white/5 rounded-2xl p-6">
              <div className="flex justify-between items-center mb-6">
                <h3 className="text-white font-medium flex items-center gap-2">
                  <Database className="text-indigo-500 w-4 h-4" />
                  Transcode Queue Depth
                </h3>
              </div>
              <div className="h-[300px] w-full">
                <ResponsiveContainer width="100%" height="100%">
                  <LineChart data={metrics}>
                    <CartesianGrid strokeDasharray="3 3" stroke="#ffffff05" vertical={false} />
                    <XAxis dataKey="time" stroke="#ffffff20" fontSize={12} tickLine={false} axisLine={false} />
                    <YAxis stroke="#ffffff20" fontSize={12} tickLine={false} axisLine={false} />
                    <Tooltip 
                      contentStyle={{ backgroundColor: '#141414', border: '1px solid #ffffff10', borderRadius: '8px' }}
                      itemStyle={{ color: '#6366f1' }}
                    />
                    <Line type="stepAfter" dataKey="queue" stroke="#6366f1" strokeWidth={2} dot={false} />
                  </LineChart>
                </ResponsiveContainer>
              </div>
            </div>
          </div>
        )}

        {activeTab === "logs" && (
          <div className="bg-[#0d0d0d] border border-white/5 rounded-2xl p-8">
            <div className="flex justify-between items-center mb-6">
              <h3 className="text-white font-semibold text-lg">System Logs (Loki)</h3>
              <div className="flex gap-2">
                <input 
                  type="text" 
                  placeholder="Filter logs..." 
                  className="bg-black border border-white/10 rounded-lg px-4 py-2 text-sm text-white focus:outline-none focus:border-emerald-500/50"
                />
                <button className="px-4 py-2 bg-white/5 hover:bg-white/10 text-white text-sm rounded-lg transition-all">Search</button>
              </div>
            </div>
            <div className="bg-black/50 rounded-xl p-4 font-mono text-xs text-zinc-400 h-[500px] overflow-y-auto space-y-2">
              <p className="text-zinc-600 italic">Connecting to Loki stream...</p>
              <p><span className="text-emerald-500">[INFO]</span> 2026-03-17 20:50:49 - AdServer initialized successfully</p>
              <p><span className="text-emerald-500">[INFO]</span> 2026-03-17 20:51:12 - Transcoder worker joined cluster</p>
              <p><span className="text-amber-500">[WARN]</span> 2026-03-17 20:52:05 - High latency detected on Redis node 1</p>
              <p><span className="text-emerald-500">[INFO]</span> 2026-03-17 20:52:30 - AI Agent polling system state...</p>
            </div>
          </div>
        )}

        {activeTab === "agent" && (
          <div className="space-y-8">
            <div className="bg-[#0d0d0d] border border-white/5 rounded-2xl p-8">
              <div className="flex justify-between items-start mb-6">
                <div>
                  <h3 className="text-white font-semibold text-lg">AI Operations Control</h3>
                  <p className="text-sm text-zinc-500 mt-1">Manually trigger AI analysis or configure autonomous behaviors.</p>
                </div>
                <button 
                  onClick={async () => {
                    setIsRefreshing(true);
                    try {
                      await fetch("/api/agent/alert", {
                        method: "POST",
                        headers: { "Content-Type": "application/json" },
                        body: JSON.stringify({
                          alerts: [{
                            labels: { alertname: "ManualTestAlert", severity: "critical" },
                            annotations: { value: "100" }
                          }]
                        })
                      });
                      setTimeout(fetchStatus, 2000);
                    } catch (error) {
                      console.error("Failed to trigger alert", error);
                    } finally {
                      setIsRefreshing(false);
                    }
                  }}
                  className="px-6 py-2 bg-amber-500 hover:bg-amber-600 text-black font-bold rounded-lg transition-all"
                >
                  Trigger Mock Alert
                </button>
              </div>
              
              <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
                <div className="p-4 bg-black/40 border border-white/5 rounded-xl">
                  <span className="text-[10px] font-mono text-zinc-600 uppercase tracking-widest">Model</span>
                  <p className="text-white font-medium mt-1">Gemini 2.0 Flash</p>
                </div>
                <div className="p-4 bg-black/40 border border-white/5 rounded-xl">
                  <span className="text-[10px] font-mono text-zinc-600 uppercase tracking-widest">Mode</span>
                  <p className="text-white font-medium mt-1">Autonomous (Safe Only)</p>
                </div>
                <div className="p-4 bg-black/40 border border-white/5 rounded-xl">
                  <span className="text-[10px] font-mono text-zinc-600 uppercase tracking-widest">Last Action</span>
                  <p className="text-white font-medium mt-1">{history[0]?.action || "None"}</p>
                </div>
              </div>
            </div>

            <div className="bg-[#0d0d0d] border border-white/5 rounded-2xl overflow-hidden">
              <div className="p-6 border-b border-white/5">
                <h3 className="text-white font-medium flex items-center gap-2">
                  <Bot className="text-amber-500 w-4 h-4" />
                  Full Agent History
                </h3>
              </div>
              <div className="overflow-x-auto">
                <table className="w-full text-left border-collapse">
                  <thead>
                    <tr className="text-xs font-mono uppercase tracking-widest text-zinc-500 border-b border-white/5">
                      <th className="px-6 py-4 font-normal">Timestamp</th>
                      <th className="px-6 py-4 font-normal">Alert</th>
                      <th className="px-6 py-4 font-normal">Diagnosis</th>
                      <th className="px-6 py-4 font-normal">Action</th>
                      <th className="px-6 py-4 font-normal">Outcome</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-white/5">
                    {history.length > 0 ? history.map((item, idx) => (
                      <tr key={idx} className="hover:bg-white/[0.02] transition-colors group">
                        <td className="px-6 py-4 text-sm font-mono">{new Date(item.timestamp * 1000).toLocaleTimeString()}</td>
                        <td className="px-6 py-4 text-sm text-white font-medium">{item.alert}</td>
                        <td className="px-6 py-4 text-sm max-w-md truncate text-zinc-500 group-hover:text-zinc-300">{item.diagnosis}</td>
                        <td className="px-6 py-4 text-sm font-mono text-zinc-400">{item.action}</td>
                        <td className="px-6 py-4">
                          <span className={cn(
                            "px-2 py-1 rounded-full text-[10px] font-bold uppercase tracking-tighter",
                            item.outcome === "success" ? "bg-emerald-500/10 text-emerald-500" : 
                            item.outcome === "error" ? "bg-red-500/10 text-red-500" : "bg-blue-500/10 text-blue-500"
                          )}>
                            {item.outcome}
                          </span>
                        </td>
                      </tr>
                    )) : (
                      <tr>
                        <td colSpan={5} className="px-6 py-12 text-center text-zinc-600 italic">No activity history found.</td>
                      </tr>
                    )}
                  </tbody>
                </table>
              </div>
            </div>
          </div>
        )}

        {activeTab === "settings" && (
          <div className="max-w-2xl space-y-8">
            <div className="bg-[#0d0d0d] border border-white/5 rounded-2xl p-8">
              <h3 className="text-white font-semibold text-lg mb-6">Infrastructure Credentials</h3>
              <div className="space-y-6">
                <div className="space-y-2">
                  <label className="text-xs font-mono uppercase text-zinc-500">Redis Password</label>
                  <input 
                    type="password" 
                    placeholder="••••••••••••"
                    className="w-full bg-black border border-white/10 rounded-xl px-4 py-3 text-white focus:outline-none focus:border-emerald-500/50 transition-colors"
                  />
                </div>
                <div className="space-y-2">
                  <label className="text-xs font-mono uppercase text-zinc-500">Gemini API Key</label>
                  <input 
                    type="password" 
                    placeholder="••••••••••••"
                    className="w-full bg-black border border-white/10 rounded-xl px-4 py-3 text-white focus:outline-none focus:border-emerald-500/50 transition-colors"
                  />
                </div>
                <div className="space-y-2">
                  <label className="text-xs font-mono uppercase text-zinc-500">GitHub PAT</label>
                  <input 
                    type="password" 
                    placeholder="••••••••••••"
                    className="w-full bg-black border border-white/10 rounded-xl px-4 py-3 text-white focus:outline-none focus:border-emerald-500/50 transition-colors"
                  />
                </div>
                <button className="w-full py-3 bg-emerald-500 hover:bg-emerald-600 text-black font-bold rounded-xl transition-all shadow-lg shadow-emerald-500/20">
                  Save Changes
                </button>
              </div>
            </div>

            <div className="bg-[#0d0d0d] border border-white/5 rounded-2xl p-8">
              <h3 className="text-white font-semibold text-lg mb-6">System Maintenance</h3>
              <div className="grid grid-cols-2 gap-4">
                <button className="p-4 border border-white/10 rounded-xl hover:bg-white/5 transition-colors text-left group">
                  <RefreshCw className="w-5 h-5 mb-2 text-zinc-500 group-hover:text-white transition-colors" />
                  <span className="block text-sm font-medium text-white">Restart Stack</span>
                  <span className="text-xs text-zinc-500">Restart all monitoring services.</span>
                </button>
                <button className="p-4 border border-white/10 rounded-xl hover:bg-white/5 transition-colors text-left group">
                  <Database className="w-5 h-5 mb-2 text-zinc-500 group-hover:text-white transition-colors" />
                  <span className="block text-sm font-medium text-white">Backup Configs</span>
                  <span className="text-xs text-zinc-500">Create a snapshot of current settings.</span>
                </button>
              </div>
            </div>
          </div>
        )}
      </main>
    </div>
  );
}

// --- Sub-components ---

function NavItem({ icon, label, active, onClick }: { icon: React.ReactNode, label: string, active?: boolean, onClick: () => void }) {
  return (
    <button 
      onClick={onClick}
      className={cn(
        "w-full flex items-center gap-3 px-4 py-3 rounded-xl transition-all duration-200 group",
        active 
          ? "bg-emerald-500/10 text-emerald-500" 
          : "text-zinc-500 hover:text-zinc-300 hover:bg-white/5"
      )}
    >
      <span className={cn("transition-colors", active ? "text-emerald-500" : "text-zinc-600 group-hover:text-zinc-400")}>
        {icon}
      </span>
      <span className="text-sm font-medium tracking-tight">{label}</span>
      {active && <div className="ml-auto w-1.5 h-1.5 rounded-full bg-emerald-500" />}
    </button>
  );
}

function StatusCard({ name, status }: ServiceStatus) {
  const isOk = status === "ok";
  const isError = status === "error";
  const isLoading = status === "loading";

  return (
    <div className="bg-[#0d0d0d] border border-white/5 rounded-2xl p-5 flex flex-col justify-between hover:border-white/10 transition-colors">
      <div className="flex justify-between items-start mb-4">
        <div className={cn(
          "p-2 rounded-lg",
          isOk ? "bg-emerald-500/10 text-emerald-500" : 
          isError ? "bg-red-500/10 text-red-500" : "bg-zinc-500/10 text-zinc-500"
        )}>
          {name.includes("Agent") ? <Bot size={20} /> : 
           name.includes("Exporter") ? <Activity size={20} /> : 
           name.includes("Prometheus") ? <Server size={20} /> : <Database size={20} />}
        </div>
        <div className={cn(
          "w-2 h-2 rounded-full",
          isOk ? "bg-emerald-500 shadow-[0_0_8px_rgba(16,185,129,0.5)]" : 
          isError ? "bg-red-500 shadow-[0_0_8px_rgba(239,68,68,0.5)]" : "bg-zinc-700 animate-pulse"
        )} />
      </div>
      <div>
        <h4 className="text-white font-medium text-sm truncate">{name}</h4>
        <p className="text-[10px] font-mono uppercase tracking-widest text-zinc-600 mt-1">
          {isLoading ? "Checking..." : isOk ? "Online" : "Offline"}
        </p>
      </div>
    </div>
  );
}
