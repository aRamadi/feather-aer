//
//  SelectedCertificate.swift
//  Feather
//

import Foundation

/// The certificate to sign with, remembered by what it is rather than its place in
/// the list, which changes when others are added or deleted.
enum SelectedCertificate {
	static let key = "feather.selectedCertID"
	/// Its place in the list, as it was remembered before.
	static let oldKey = "feather.selectedCert"
	
	static var id: String? {
		get { UserDefaults.standard.string(forKey: key).flatMap { $0.isEmpty ? nil : $0 } }
		set { UserDefaults.standard.set(newValue ?? "", forKey: key) }
	}
	
	/// - Parameter ids: All certificates, newest first.
	static func migrate(from ids: [String?]) {
		guard UserDefaults.standard.object(forKey: key) == nil, !ids.isEmpty else { return }
		let place = UserDefaults.standard.integer(forKey: oldKey)
		id = ids.indices.contains(place) ? ids[place] : nil
	}
	
	/// Selects a new certificate if nothing is selected, so the first one just works.
	static func added(_ new: String, others: [String?]) {
		if let id, others.contains(id) { return }
		id = new
	}
	
	/// Moves on to another when the selected one is deleted.
	static func deleted(_ old: String?, next: String?) {
		if id == old { id = next }
	}
}
