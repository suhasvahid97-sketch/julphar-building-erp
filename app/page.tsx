





                        <th className="px-2 py-3 text-center">
                          Share Admin
                        </th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {profiles.map((user) => (
                        <tr key={user.id}>
                          <td className="px-3 py-4">
                            <p className="font-bold">{user.full_name}</p>
                            <p className="text-slate-500">{user.email}</p>
                          </td>

                          <td className="px-3 py-4">
                            <button
                              onClick={() =>
                                updateUserProfile(user.id, {
                                  is_verified: !user.is_verified,
                                })
                              }
                              className={`flex items-center gap-1 rounded-full px-2.5 py-1 font-semibold ${
                                user.is_verified
                                  ? "bg-green-100 text-green-700"
                                  : "bg-amber-100 text-amber-700"
                              }`}
                            >
                              {user.is_verified ? (
                                <>
                                  <CheckCircle2 size={13} /> Verified
                                </>
                              ) : (
                                <>
                                  <XCircle size={13} /> Pending
                                </>
                              )}
                            </button>
                          </td>

                          <td className="px-3 py-4">
                            <select
                              value={user.role}
                              onChange={(e) =>
                                updateUserProfile(user.id, {
                                  role: e.target.value as any,
                                })
                              }
                              className="rounded border border-slate-200 bg-white px-2 py-1 font-medium"
                            >
                              <option value="MAIN_ADMIN">MAIN_ADMIN</option>
                              <option value="SUB_ADMIN">SUB_ADMIN</option>
                              <option value="STAFF">STAFF</option>
                            </select>
                          </td>

                          <td className="px-3 py-4">
                            <select
                              value={user.assigned_store_id || ""}
                              onChange={(e) =>
                                updateUserProfile(user.id, {
                                  assigned_store_id: e.target.value || null,
                                })
                              }
                              className="rounded border border-slate-200 bg-white px-2 py-1"
                            >
                              <option value="">All Branches</option>
                              {stores.map((s) => (
                                <option key={s.id} value={s.id}>
                                  {s.name}
                                </option>
                              ))}
                            </select>
                          </td>

                          {(
                            [
                              "perm_view_landed_cost",
                              "perm_view_selling_price",
                              "perm_billing",
                              "perm_stock_in",
                              "perm_hrms_rent",
                              "perm_manage_branches",
                              "perm_manage_users",
                            ] as const
                          ).map((permKey) => (
                            <td key={permKey} className="px-2 py-4 text-center">
                              <input
                                type="checkbox"
                                checked={Boolean(user[permKey])}
                                onChange={(e) =>
                                  updateUserProfile(user.id, {
                                    [permKey]: e.target.checked,
                                  })
                                }
                                className="h-4 w-4 rounded border-slate-300 text-blue-600"
                              />
                            </td>
                          ))}
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              </div>
            )}
          </div>
        </div>
      </div>
    </main>
  );
}





