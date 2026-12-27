//
//  SignerMessage.swift
//  Feather
//

import Foundation

/// Turns what the signer prints into lines for the log.
enum SignerMessage {
	/// The first two name the owner of the certificate. The rest is in the log already, or says nothing.
	private static let _hidden = [
		"SubjectCN:", "TeamId:", "AppName:", "BundleId:", "Version:", "ReadCache:", "Exclude MobileProvision:",
		"Signing:", "Signed Failed", "Failed!", "Success!", "Done.", "Realloc CodeSignature", "InjectDylib:",
		"No enough CodeSignature space"
	]
	
	private static let _explained = [
		"Can't load p12 or private key file": "The certificate couldn't be opened. Its file or password may be wrong.",
		"Can't find paired certificate and private key": "The certificate and its profile don't belong together.",
		"Can't find provision file": "The certificate's profile wasn't found.",
		"Can't find TeamId": "The certificate's profile couldn't be read.",
		"Can't read entitlements file": "The entitlements couldn't be read.",
		"Can't find free space of LoadCommands": "There's no room in the program for more.",
		"Unknown issuer hash": "The certificate wasn't issued by an Apple authority Feather knows."
	]
	
	/// - Parameter folder: Where the app is while it's signed, which is left out.
	static func lines(from message: String, isError: Bool, folder: String = "") -> [(text: String, level: InstallLog.Level)] {
		message.split(whereSeparator: \.isNewline).compactMap { line in
			var text = String(line)
			if !folder.isEmpty { text = text.replacingOccurrences(of: folder + "/", with: "") }
			text = text.replacingOccurrences(of: ">>>", with: "")
				.split(whereSeparator: \.isWhitespace)
				.joined(separator: " ")
			guard !text.isEmpty, !_hidden.contains(where: text.hasPrefix) else { return nil }
			
			if let known = _explained.first(where: { text.contains($0.key) }) {
				return (known.value, isError ? .error : .detail)
			}
			if text.hasPrefix("SignFile: ") {
				text = "Signing " + text.dropFirst("SignFile: ".count)
			} else if text.hasPrefix("SignFolder: ") {
				text = "Signing " + text.dropFirst("SignFolder: ".count)
			}
			text = text.replacingOccurrences(of: ", [0-9]+us\\)$", with: ")", options: .regularExpression)
			return (text, isError ? .error : .detail)
		}
	}
}
