export default function Leaderboard({ rows = [], loading = false }) {
  return (
    <section className="panel leaderboard-panel">
      <div className="panel-heading">
        <h2>Leaderboard</h2>
        {loading ? <span className="status-pill">Syncing</span> : null}
      </div>
      <div className="table-scroll">
        <table>
          <thead>
            <tr>
              <th>#</th>
              <th>Player</th>
              <th>W</th>
              <th>L</th>
              <th>D</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((row, index) => (
              <tr key={row.user_id ?? row.id ?? row.username}>
                <td>{index + 1}</td>
                <td>{row.username}</td>
                <td>{row.wins ?? 0}</td>
                <td>{row.losses ?? 0}</td>
                <td>{row.draws ?? 0}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </section>
  );
}
