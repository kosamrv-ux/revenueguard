import { useState, useEffect } from "react";
import { Users, Settings, Trash2, UserPlus, Check } from "lucide-react";
import { useAuth } from "@/contexts/AuthContext";
import { apiClient } from "@/api/client";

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

export default function OrganizationSettingsPage() {
  const { activeOrgId } = useAuth();
  const [members, setMembers] = useState<Member[]>([]);
  const [inviteEmail, setInviteEmail] = useState("");
  const [inviteRole, setInviteRole] = useState<"analyst" | "viewer">("analyst");
  const [isInviting, setIsInviting] = useState(false);
  const [inviteSuccess, setInviteSuccess] = useState(false);
  const [isLoading, setIsLoading] = useState(true);
  const [removingId, setRemovingId] = useState<number | null>(null);

  useEffect(() => {
    if (!activeOrgId) return;
    setIsLoading(true);
    apiClient
      .get(`/api/v1/organizations/${activeOrgId}/members`)
      .then((res) => setMembers(res.data.data ?? []))
      .finally(() => setIsLoading(false));
  }, [activeOrgId]);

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

  return (
    <div className="space-y-8 max-w-2xl">
      <div>
        <h1 className="text-2xl font-semibold text-slate-100 flex items-center gap-2">
          <Settings className="h-6 w-6 text-indigo-400" />
          Organization Settings
        </h1>
      </div>

      {/* Team members */}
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
    </div>
  );
}
