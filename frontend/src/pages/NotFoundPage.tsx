import { Link } from "react-router-dom";
import { Shield, ArrowLeft } from "lucide-react";

export default function NotFoundPage() {
  return (
    <div className="min-h-screen bg-slate-950 flex items-center justify-center p-4">
      <div className="text-center">
        <div className="flex items-center justify-center gap-2 mb-8">
          <Shield className="h-6 w-6 text-indigo-400" />
          <span className="text-xl font-bold text-slate-100">
            Revenue<span className="text-indigo-400">Guard</span>
          </span>
        </div>
        <h1 className="text-6xl font-bold text-slate-700 mb-4">404</h1>
        <p className="text-lg text-slate-400 mb-8">
          The page you are looking for does not exist.
        </p>
        <Link
          to="/dashboard"
          className="inline-flex items-center gap-2 px-4 py-2 bg-indigo-600 hover:bg-indigo-500 text-white rounded-lg transition-colors text-sm font-medium"
        >
          <ArrowLeft className="h-4 w-4" />
          Back to Dashboard
        </Link>
      </div>
    </div>
  );
}
