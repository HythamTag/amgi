//
//  TemplateEditorDestination.swift
//  TemplatesFeature
//
//  Created by Vladimir Gusev on 18.08.2026.
//

import Foundation
import CasePaths

/// Everything the template editor can present; one at a time.
@CasePathable
@dynamicMemberLookup
enum TemplateEditorDestination {
    case saveError(String)
    case discardChanges
    case preview
}
