import { useState, useEffect } from "react";
import { Users, Settings, Trash2, UserPlus, Check, Key, Shield, Globe } from "lucide-react";
import { useAuth } from "@/contexts/AuthContext";
import { apiClient } from "@/api/client";

interface ApiKey {
  id: number;
  name: string;
  token_hint: string;
  scopes: string[];
  active: boolean;
  last_used_at: string | null;
  expires_at: string | null;
  created_at: string;
}

interface WebhookEndpoint {
  id: number;
  url: string;
  event_types: string[];
  description: string | null;
  disabled_at: string | null;
  created_at: string;
}

interface Member {
  id: number;
  user_id: number;
  role: "owner" | "analyst" | "viewer";
  email: string;
  full_name: string;
  accepted: boolean;
  joined_at: string | null;
}

const ROLE_LABELS: Record<string, string> = {
  owner: "Owner",
  analyst: "Analyst",
  viewer: "Viewer",
};

type SettingsTab = "members" | "api-keys" | "webhooks" | "security";

export default function OrganizationSettingsPage() {
  const { activeOrgId } = useAuth();
  const [activeTab, setActiveTab] = useState<SettingsTab>("members");
  const [members, setMembers] = useState<Member[]>([]);
  const [apiKeys, setApiKeys]     = useState<ApiKey[]>([]);
  const [webhooks, setWebhooks]   = useState<WebhookEndpoint[]>([]);
  const [inviteEmail, setInviteEmail] = useState("");
  const [inviteRole, setInviteRole] = useState<"analyst" | "viewer">("analyst");
  const [isInviting, setIsInviting] = useState(false);
  const [inviteSuccess, setInviteSuccess] = useState(false);
  const [isLoading, setIsLoading] = useState(true);
  const [removingId, setRemovingId] = useState<number | null>(null);
  const [newKeyName, setNewKeyName]   = useState("");
  const [createdToken, setCreatedToken] = useState<string | null>(null);

  useEffect(() => {
    if (!activeOrgId) return;
    setIsLoading(true);
    Promise.all([
      apiClient.get(`/api/v1/organizations/${activeOrgId}/members`),
      apiClient.get(`/api/v1/organizations/${activeOrgId}/api_keys`),
      apiClient.get(`/api/v1/organizations/${activeOrgId}/webhook_endpoints`),
    ])
      .then(([membersRes, keysRes, webhooksRes]) => {
        setMembers(membersRes.data.data ?? []);
        setApiKeys(keysRes.data.data ?? []);
        setWebhooks(webhooksRes.data.data ?? []);
      })
      .finally(() => setIsLoading(false));
  }, [activeOrgId]);

  const handleCreateKey = async () => {
    if (!activeOrgId || !newKeyName.trim()) return;
    const res = await apiClient.post(`/api/v1/organizations/${activeOrgId}/api_keys`, {
      api_key: { name: newKeyName, scopes: ["read", "write"] },
    });
    setApiKeys((prev) => [res.data.data, ...prev]);
    setCreatedToken(res.data.raw_token);
    setNewKeyName("");
  };

  const handleRevokeKey = async (keyId: number) => {
    if (!activeOrgId) return;
    await apiClient.delete(`/api/v1/organizations/${activeOrgId}/api_keys/${keyId}`);
    setApiKeys((prev) => prev.filter((k) => k.id !== keyId));
  };

  const handleInvite = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!activeOrgId || !inviteEmail) return;
    setIsInviting(true);
    try {
      const res = await apiClient.post(`/api/v1/organizations/${activeOrgId}/members`, {
        email: inviteEmail,
        role: inviteRole,
      });
      setMembers((prev) => [...prev, res.data.data]);
      setInviteEmail("");
      setInviteSuccess(true);
      setTimeout(() => setInviteSuccess(false), 3000);
    } finally {
      setIsInviting(false);
    }
  };

  const handleRemove = async (memberId: number) => {
    if (!activeOrgId) return;
    setRemovingId(memberId);
    try {
      await apiClient.delete(`/api/v1/organizations/${activeOrgId}/members/${memberId}`);
      setMembers((prev) => prev.filter((m) => m.id !== memberId));
    } finally {
      setRemovingId(null);
    }
  };

  const tabs: { id: SettingsTab; label: string; icon: React.ReactNode }[] = [
    { id: "members",   label: "Members",   icon: <Users className="h-4 w-4" /> },
    { id: "api-keys",  label: "API Keys",  icon: <Key className="h-4 w-4" /> },
    { id: "webhooks",  label: "Webhooks",  icon: <Globe className="h-4 w-4" /> },
    { id: "security",  label: "Security",  icon: <Shield className="h-4 w-4" /> },
  ];

  return (
    <div className="space-y-8 max-w-3xl">
      <div>
        <h1 className="text-2xl font-semibold text-slate-100 flex items-center gap-2">
          <Settings className="h-6 w-6 text-indigo-400" />
          Organization Settings
        </h1>
      </div>

      {/* Tab bar */}
      <div className="flex gap-1 border-b border-slate-700">
        {tabs.map((tab) => (
          <button
            key={tab.id}
            onClick={() => setActiveTab(tab.id)}
            className={`flex items-center gap-1.5 px-4 py-2 text-sm font-medium rounded-t transition-colors ${
              activeTab === tab.id
                ? "border-b-2 border-indigo-400 text-indigo-300"
                : "text-slate-500 hover:text-slate-300"
            }`}
          >
            {tab.icon}
            {tab.label}
          </button>
        ))}
      </div>

      {/* API Keys tab */}
      {activeTab === "api-keys" && (
        <section>
          <h2 className="text-lg font-medium text-slate-200 flex items-center gap-2 mb-4">
            <Key className="h-5 w-5 text-slate-400" />
            API Keys
          </h2>

          {createdToken && (
            <div className="mb-4 p-4 bg-amber-900/30 border border-amber-500/50 rounded-lg">
              <p className="text-sm font-semibold text-amber-300 mb-2">
                Copy your new API key — it will not be shown again.
              </p>
              <code className="block text-xs font-mono text-amber-200 break-all bg-amber-950/40 p-2 rounded">
                {createdToken}
              </code>
              <button
                onClick={() => setCreatedToken(null)}
                className="mt-2 text-xs text-amber-500 underline hover:text-amber-300"
              >
                Dismiss
              </button>
            </div>
          )}

          <div className="flex gap-2 mb-4">
            <input
              type="text"
              placeholder="Key name (e.g. CI/CD pipeline)"
              value={newKeyName}
              onChange={(e) => setNewKeyName(e.target.value)}
              className="flex-1 px-3 py-2 bg-slate-800 border border-slate-700 rounded-lg text-slate-100 placeholder:text-slate-500 text-sm focus:outline-none focus:ring-2 focus:ring-indigo-500"
            />
            <button
              onClick={handleCreateKey}
              disabled={!newKeyName.trim()}
              className="px-4 py-2 bg-indigo-600 hover:bg-indigo-500 text-white text-sm font-medium rounded-lg transition-colors disabled:opacity-50"
            >
              Create key
            </button>
          </div>

          <div className="card divide-y divide-slate-800">
            {apiKeys.length === 0 ? (
              <div className="py-8 text-center text-slate-500">No API keys yet.</div>
            ) : (
              apiKeys.map((key) => (
                <div key={key.id} className="flex items-center justify-between px-4 py-3">
                  <div>
                    <p className="text-sm font-medium text-slate-200">{key.name}</p>
                    <p className="text-xs text-slate-500 font-mono">{key.token_hint}</p>
                  </div>
                  <div className="flex items-center gap-3">
                    <span className="text-xs text-slate-400">
                      {key.last_used_at ? `Used ${new Date(key.last_used_at).toLocaleDateString()}` : "Never used"}
                    </span>
                    <button
                      onClick={() => handleRevokeKey(key.id)}
                      className="text-slate-500 hover:text-red-400 transition-colors"
                    >
                      <Trash2 className="h-4 w-4" />
                    </button>
                  </div>
                </div>
              ))
            )}
          </div>
        </section>
      )}

      {/* Webhooks tab */}
      {activeTab === "webhooks" && (
        <section>
          <h2 className="text-lg font-medium text-slate-200 flex items-center gap-2 mb-4">
            <Globe className="h-5 w-5 text-slate-400" />
            Webhook Endpoints
          </h2>
          <div className="card divide-y divide-slate-800">
            {webhooks.length === 0 ? (
              <div className="py-8 text-center text-slate-500">No webhook endpoints configured.</div>
            ) : (
              webhooks.map((wh) => (
                <div key={wh.id} className="px-4 py-3">
                  <p className="text-sm font-mono text-slate-200 truncate">{wh.url}</p>
                  <p className="text-xs text-slate-500 mt-0.5">
                    {wh.event_types.join(", ")}
                  </p>
                </div>
              ))
            )}
          </div>
        </section>
      )}

      {/* Security tab */}
      {activeTab === "security" && (
        <section>
          <h2 className="text-lg font-medium text-slate-200 flex items-center gap-2 mb-4">
            <Shield className="h-5 w-5 text-slate-400" />
            Security
          </h2>
          <p className="text-sm text-slate-400">
            MFA enforcement, IP allowlists, and session policies are managed by your
            organization administrator via the enterprise settings panel.
          </p>
        </section>
      )}

      {/* Team members */}
      {activeTab === "members" && (
      <section>
        <h2 className="text-lg font-medium text-slate-200 flex items-center gap-2 mb-4">
          <Users className="h-5 w-5 text-slate-400" />
          Team Members
        </h2>

        <div className="card divide-y divide-slate-800 mb-4">
          {isLoading ? (
            <div className="py-8 text-center text-slate-500">Loading members…</div>
          ) : (
            members.map((member) => (
              <div key={member.id} className="flex items-center justify-between px-4 py-3">
                <div>
                  <p className="text-sm font-medium text-slate-200">{member.full_name}</p>
                  <p className="text-xs text-slate-500">{member.email}</p>
                </div>
                <div className="flex items-center gap-3">
                  <span className="text-xs bg-slate-700 text-slate-300 px-2 py-0.5 rounded-full">
                    {ROLE_LABELS[member.role]}
                  </span>
                  {!member.accepted && (
                    <span className="text-xs text-yellow-400">Pending</span>
                  )}
                  {member.role !== "owner" && (
                    <button
                      onClick={() => handleRemove(member.id)}
                      disabled={removingId === member.id}
                      className="text-slate-500 hover:text-red-400 transition-colors disabled:opacity-50"
                    >
                      <Trash2 className="h-4 w-4" />
                    </button>
                  )}
                </div>
              </div>
            ))
          )}
        </div>

        {/* Invite form */}
        <form onSubmit={handleInvite} className="card">
          <h3 className="text-sm font-medium text-slate-300 mb-3 flex items-center gap-1.5">
            <UserPlus className="h-4 w-4" />
            Invite Team Member
          </h3>
          <div className="flex gap-2">
            <input
              type="email"
              placeholder="colleague@company.com"
              value={inviteEmail}
              onChange={(e) => setInviteEmail(e.target.value)}
              required
              className="flex-1 px-3 py-2 bg-slate-800 border border-slate-700 rounded-lg text-slate-100 placeholder:text-slate-500 text-sm focus:outline-none focus:ring-2 focus:ring-indigo-500"
            />
            <select
              value={inviteRole}
              onChange={(e) => setInviteRole(e.target.value as "analyst" | "viewer")}
              className="px-3 py-2 bg-slate-800 border border-slate-700 rounded-lg text-slate-300 text-sm"
            >
              <option value="analyst">Analyst</option>
              <option value="viewer">Viewer</option>
            </select>
            <button
              type="submit"
              disabled={isInviting}
              className="px-4 py-2 bg-indigo-600 hover:bg-indigo-500 text-white text-sm font-medium rounded-lg transition-colors disabled:opacity-50 flex items-center gap-1.5"
            >
              {inviteSuccess ? (
                <>
                  <Check className="h-4 w-4" /> Sent
                </>
              ) : isInviting ? (
                "Sending…"
              ) : (
                "Invite"
              )}
            </button>
          </div>
          <p className="text-xs text-slate-500 mt-2">
            Analyst: can view and action anomalies. Viewer: read-only access.
          </p>
        </form>
      </section>
      )}
    </div>
  );
}
